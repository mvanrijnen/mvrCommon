unit mvr.Core.AuthThrottle;

{ Rate limiting of failed logins per key (surface + client address). After MaxFailures failures within the window
  every request with that key is refused (HTTP 429) for the lockout time. A client that logs in correctly never
  notices it: a success clears its counter. Cross-platform (RTL only).

  Origin: IPTVGateway (IPTV.Api.AuthThrottle) and CoinTrader (the login lockout of CoinTrader.App.Auth).

  - Times come from a monotonic clock (mvr.Core.Time.MonotonicMs, injectable for tests), so a DST switch or a
    clock change cannot stretch or shorten a lockout.
  - The table is capped (MaxEntries): stale entries go first, then counting entries (oldest window first);
    blocked keys are never dropped, so a flood of fresh addresses cannot lift a lockout. When the table holds only
    blocked keys, the failures of all other keys share one counter: after MaxFailures of them every key outside the
    table is locked out for the lockout time, which can hit a normal user during such an attack.
  - X-Forwarded-For is only believed from TrustedProxies, walked right to left (each proxy appends the address it
    saw; the left part can be forged by the client). A port behind a hop is dropped, and an IPv4-mapped IPv6
    address (::ffff:a.b.c.d, a dual-stack socket) is the same proxy as its IPv4 address.
  - IPv6 clients are keyed by their /64: one host usually owns a whole /64 and could otherwise rotate addresses.
  - Thread-safe. }

interface

uses
  System.Generics.Collections,
  System.SyncObjs,
  System.SysUtils;

type
  /// <summary>Monotonic milliseconds (inject a fake one in tests).</summary>
  TMonotonicClock = reference to function: UInt64;

  /// <summary>Counts failed logins per key and locks a key out for a while after too many.</summary>
  TAuthThrottle = class
  private
    type
      TEntry = record
        Failures: Integer;
        WindowStartMs: UInt64;
        BlockedUntilMs: UInt64;
      end;
  private
    FLock: TCriticalSection;
    FEntries: TDictionary<string, TEntry>;
    FUntracked: TEntry; // the shared counter of the keys that do not fit in the table
    FTrustedProxies: TArray<string>;
    FMaxFailures: Integer;
    FWindowMs: UInt64;
    FLockoutMs: UInt64;
    FMaxEntries: Integer;
    FClock: TMonotonicClock;
    procedure CountFailure(var AEntry: TEntry; const ANowMs: UInt64);
    function MakeRoomLocked(const ANowMs: UInt64): Boolean;
    function GetTrustedProxies: TArray<string>;
    procedure SetTrustedProxies(const AValue: TArray<string>);
    function IsTrustedProxy(const AIp: string): Boolean;
  public
    const
      cDefaultMaxFailures = 10;
      cDefaultWindowSec = 300;
      cDefaultLockoutSec = 300;
      cDefaultMaxEntries = 10000;
      cHttpTooManyRequests = 429;
      scHeaderForwardedFor = 'X-Forwarded-For';
    /// <summary>AMaxFailures failures within AWindowSec lock a key out for ALockoutSec; at most AMaxEntries keys
    /// (0 = default). AClock nil = the system monotonic clock.</summary>
    constructor Create(const AMaxFailures: Integer = cDefaultMaxFailures; const AWindowSec: Integer = cDefaultWindowSec;
      const ALockoutSec: Integer = cDefaultLockoutSec; const AMaxEntries: Integer = 0; const AClock: TMonotonicClock = nil);
    /// <summary>Frees the counters.</summary>
    destructor Destroy; override;
    /// <summary>Is the key locked out now? ARetryAfterSec = seconds left (for a Retry-After header).</summary>
    function IsBlocked(const AKey: string; out ARetryAfterSec: Integer): Boolean;
    /// <summary>Notes one failed login.</summary>
    procedure RegisterFailure(const AKey: string);
    /// <summary>Notes a successful login: forgets the failures (a running lockout stays until it ends).</summary>
    procedure RegisterSuccess(const AKey: string);
    /// <summary>The client address: the right-most X-Forwarded-For hop that is not a trusted proxy when ARemoteIp
    /// is a trusted proxy, else ARemoteIp.</summary>
    function ClientAddress(const ARemoteIp, AForwardedFor: string): string;
    /// <summary>Is the request from the local network: a private client address, and every X-Forwarded-For hop private
    /// too (a chain of proxies names its internet client further to the left)?</summary>
    function IsLocalClient(const ARemoteIp, AForwardedFor: string): Boolean;
    /// <summary>Lockout key: ASurface + ':' + the client address (IPv6 reduced to its /64).</summary>
    function ClientKey(const ASurface, ARemoteIp, AForwardedFor: string): string;
    /// <summary>Forgets all counters.</summary>
    procedure Reset;
    /// <summary>Exact IPs of reverse proxies whose X-Forwarded-For is believed. Empty = the header is ignored.</summary>
    property TrustedProxies: TArray<string> read GetTrustedProxies write SetTrustedProxies;
  end;

/// <summary>All X-Forwarded-For header lines as one value, in order; blank lines dropped.</summary>
function JoinForwardedFor(const ALines: TArray<string>): string;
/// <summary>The address used in a key: IPv4 as is, an IPv4-mapped IPv6 address as its IPv4, other IPv6 as its /64
/// prefix ("2001:db8:1:2::/64"); anything that is no address trimmed and lower case.</summary>
function ClientAddressKey(const AAddress: string): string;

implementation

uses
  System.Generics.Defaults,
  System.Math,
  mvr.Core.Time,
  mvr.Core.Url;

const
  cEvictDivisor = 10;
  cMsPerSec = 1000;
  cIPv6PrefixGroups = 4;
  scKeySeparator = ':';
  scForwardedSeparator = ',';
  scForwardedJoin = ', ';
  scIPv6PrefixSuffix = '::/64';

function JoinForwardedFor(const ALines: TArray<string>): string;
var
  lLine: string;
begin
  Result := '';
  for lLine in ALines do
  begin
    if lLine.Trim <> '' then
    begin
      if Result <> '' then
      begin
        Result := Result + scForwardedJoin;
      end;
      Result := Result + lLine.Trim;
    end;
  end;
end;

// AAddress without a port: 'a.b.c.d:port' and '[ipv6]:port'; anything else unchanged.
function WithoutPort(const AAddress: string): string;
var
  lPos: Integer;
  lOctets: TArray<Byte>;
begin
  Result := AAddress;
  lPos := Result.LastIndexOf(':');
  if (lPos > 0) and (Result.Substring(0, lPos).EndsWith(']')
    or TUrl.TryParseIPv4(Result.Substring(0, lPos), lOctets)) then
  begin
    Result := Result.Substring(0, lPos);
  end;
end;

// One notation per address, to compare two of them; anything that is no address is returned as it is.
function CanonicalAddress(const AAddress: string): string;
var
  lOctets: TArray<Byte>;
  lWords: TArray<Word>;
  lWord: Word;
begin
  Result := TUrl.StripBrackets(AAddress);
  if not TUrl.TryParseIPv6(Result, lWords) then
  begin
    exit;
  end;
  if TUrl.TryMappedIPv4(lWords, lOctets) then
  begin
    exit(Format('%d.%d.%d.%d', [lOctets[0], lOctets[1], lOctets[2], lOctets[3]]));
  end;
  Result := '';
  for lWord in lWords do
  begin
    Result := Result + scKeySeparator + IntToHex(lWord, 4);
  end;
end;

function ClientAddressKey(const AAddress: string): string;
var
  lHost: string;
  lOctets: TArray<Byte>;
  lWords: TArray<Word>;
  i: Integer;
begin
  Result := LowerCase(WithoutPort(AAddress.Trim));
  lHost := TUrl.StripBrackets(Result);
  if TUrl.TryParseIPv4(lHost, lOctets) or not TUrl.TryParseIPv6(lHost, lWords) then
    exit;
  // An IPv4 client seen through an IPv6 socket gets the same key as over IPv4.
  if TUrl.TryMappedIPv4(lWords, lOctets) then
    exit(Format('%d.%d.%d.%d', [lOctets[0], lOctets[1], lOctets[2], lOctets[3]]));
  // An IPv6 host usually owns a whole /64: keying per address would give a guesser 2^64 fresh keys.
  Result := '';
  for i := 0 to cIPv6PrefixGroups - 1 do
  begin
    if i > 0 then
    begin
      Result := Result + ':';
    end;
    Result := Result + LowerCase(IntToHex(lWords[i], 1));
  end;
  Result := Result + scIPv6PrefixSuffix;
end;

constructor TAuthThrottle.Create(const AMaxFailures, AWindowSec, ALockoutSec, AMaxEntries: Integer;
  const AClock: TMonotonicClock);
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FEntries := TDictionary<string, TEntry>.Create;
  FTrustedProxies := [];
  FMaxFailures := Max(1, AMaxFailures);
  FWindowMs := UInt64(Max(0, AWindowSec)) * cMsPerSec;
  FLockoutMs := UInt64(Max(0, ALockoutSec)) * cMsPerSec;
  if AMaxEntries > 0 then
  begin
    FMaxEntries := AMaxEntries;
  end
  else
  begin
    FMaxEntries := cDefaultMaxEntries;
  end;
  FClock := AClock;
  if not Assigned(FClock) then
  begin
    FClock :=
      function: UInt64
      begin
        Result := MonotonicMs;
      end;
  end;
end;

destructor TAuthThrottle.Destroy;
begin
  FreeAndNil(FEntries);
  FreeAndNil(FLock);
  inherited Destroy;
end;

function TAuthThrottle.MakeRoomLocked(const ANowMs: UInt64): Boolean;
var
  lPair: TPair<string, TEntry>;
  lStale: TList<string>;
  lFree: TList<TPair<string, TEntry>>;
  lKey: string;
  lTarget: Integer;
  i: Integer;
begin
  if FEntries.Count < FMaxEntries then
    exit(True);
  lStale := nil;
  lFree := nil;
  try
    lStale := TList<string>.Create;
    lFree := TList<TPair<string, TEntry>>.Create;
    // 1) Entries whose window and lockout are both over carry no information.
    for lPair in FEntries do
    begin
      if lPair.Value.BlockedUntilMs <= ANowMs then
      begin
        if lPair.Value.WindowStartMs + FWindowMs < ANowMs then
        begin
          lStale.Add(lPair.Key);
        end
        else
        begin
          lFree.Add(lPair);
        end;
      end;
    end;
    for lKey in lStale do
    begin
      FEntries.Remove(lKey);
    end;
    // 2) Still full: evict counting (not blocked) entries, oldest window first. Blocked keys are never dropped.
    if FEntries.Count >= FMaxEntries then
    begin
      lFree.Sort(TComparer<TPair<string, TEntry>>.Construct(
        function(const ALeft, ARight: TPair<string, TEntry>): Integer
        begin
          if ALeft.Value.WindowStartMs < ARight.Value.WindowStartMs then
          begin
            Result := -1;
          end
          else if ALeft.Value.WindowStartMs > ARight.Value.WindowStartMs then
          begin
            Result := 1;
          end
          else
          begin
            Result := 0;
          end;
        end));
      lTarget := FMaxEntries - Max(1, FMaxEntries div cEvictDivisor);
      i := 0;
      while (FEntries.Count > lTarget) and (i < lFree.Count) do
      begin
        FEntries.Remove(lFree[i].Key);
        Inc(i);
      end;
    end;
    // 3) Full of blocked keys: the new key shares the counter for untracked keys.
    Result := FEntries.Count < FMaxEntries;
  finally
    FreeAndNil(lFree);
    FreeAndNil(lStale);
  end;
end;

function TAuthThrottle.IsBlocked(const AKey: string; out ARetryAfterSec: Integer): Boolean;
var
  lEntry: TEntry;
  lNowMs: UInt64;
begin
  ARetryAfterSec := 0;
  lNowMs := FClock;
  FLock.Acquire;
  try
    if not FEntries.TryGetValue(AKey, lEntry) then
    begin
      lEntry := FUntracked;
    end;
    Result := lEntry.BlockedUntilMs > lNowMs;
    if Result then
    begin
      ARetryAfterSec := Max(1, Integer((lEntry.BlockedUntilMs - lNowMs + cMsPerSec - 1) div cMsPerSec));
    end;
  finally
    FLock.Release;
  end;
end;

procedure TAuthThrottle.CountFailure(var AEntry: TEntry; const ANowMs: UInt64);
begin
  if AEntry.WindowStartMs + FWindowMs < ANowMs then
  begin
    AEntry.Failures := 0;
    AEntry.WindowStartMs := ANowMs;
    AEntry.BlockedUntilMs := 0;
  end;
  Inc(AEntry.Failures);
  if AEntry.Failures >= FMaxFailures then
  begin
    AEntry.BlockedUntilMs := ANowMs + FLockoutMs;
    // A new window starts after the lockout.
    AEntry.Failures := 0;
    AEntry.WindowStartMs := AEntry.BlockedUntilMs;
  end;
end;

procedure TAuthThrottle.RegisterFailure(const AKey: string);
var
  lEntry: TEntry;
  lNowMs: UInt64;
begin
  lNowMs := FClock;
  FLock.Acquire;
  try
    if not FEntries.TryGetValue(AKey, lEntry) then
    begin
      if not MakeRoomLocked(lNowMs) then
      begin
        CountFailure(FUntracked, lNowMs);
        exit;
      end;
      lEntry := Default(TEntry);
      lEntry.WindowStartMs := lNowMs;
    end;
    CountFailure(lEntry, lNowMs);
    FEntries.AddOrSetValue(AKey, lEntry);
  finally
    FLock.Release;
  end;
end;

procedure TAuthThrottle.RegisterSuccess(const AKey: string);
var
  lEntry: TEntry;
begin
  FLock.Acquire;
  try
    if not FEntries.TryGetValue(AKey, lEntry) then
      exit;
    // A running lockout is not lifted: a request that got through belongs to the same guesser.
    if lEntry.BlockedUntilMs > FClock then
      exit;
    FEntries.Remove(AKey);
  finally
    FLock.Release;
  end;
end;

function TAuthThrottle.GetTrustedProxies: TArray<string>;
begin
  FLock.Acquire;
  try
    Result := Copy(FTrustedProxies);
  finally
    FLock.Release;
  end;
end;

procedure TAuthThrottle.SetTrustedProxies(const AValue: TArray<string>);
var
  lList: TArray<string>;
  lItem: string;
begin
  lList := [];
  for lItem in AValue do
  begin
    if lItem.Trim <> '' then
    begin
      lList := lList + [lItem.Trim];
    end;
  end;
  FLock.Acquire;
  try
    FTrustedProxies := lList;
  finally
    FLock.Release;
  end;
end;

function TAuthThrottle.IsTrustedProxy(const AIp: string): Boolean;
var
  lItem: string;
  lAddress: string;
begin
  Result := False;
  lAddress := CanonicalAddress(AIp);
  FLock.Acquire;
  try
    for lItem in FTrustedProxies do
    begin
      if SameText(CanonicalAddress(lItem), lAddress) then
        exit(True);
    end;
  finally
    FLock.Release;
  end;
end;

function TAuthThrottle.ClientAddress(const ARemoteIp, AForwardedFor: string): string;
var
  lHops: TArray<string>;
  lHop: string;
  i: Integer;
begin
  Result := ARemoteIp.Trim;
  if (AForwardedFor.Trim <> '') and IsTrustedProxy(Result) then
  begin
    lHops := AForwardedFor.Split([scForwardedSeparator]);
    for i := High(lHops) downto Low(lHops) do
    begin
      lHop := WithoutPort(lHops[i].Trim);
      if lHop = '' then
        continue;
      Result := lHop;
      if not IsTrustedProxy(lHop) then
        break;
    end;
  end;
end;

function TAuthThrottle.IsLocalClient(const ARemoteIp, AForwardedFor: string): Boolean;
var
  lHop: string;
begin
  Result := TUrl.IsPrivateAddress(ClientAddress(ARemoteIp, AForwardedFor));
  if not Result then
    exit;
  // Every hop counts, not only the right-most: behind two proxies that one is the inner proxy, and the internet
  // client is further to the left. A forged hop can only make a client less local.
  for lHop in AForwardedFor.Split([scForwardedSeparator]) do
  begin
    if (lHop.Trim <> '') and not TUrl.IsPrivateAddress(WithoutPort(lHop.Trim)) then
    begin
      exit(False);
    end;
  end;
end;

function TAuthThrottle.ClientKey(const ASurface, ARemoteIp, AForwardedFor: string): string;
begin
  Result := ASurface + scKeySeparator + ClientAddressKey(ClientAddress(ARemoteIp, AForwardedFor));
end;

procedure TAuthThrottle.Reset;
begin
  FLock.Acquire;
  try
    FEntries.Clear;
    FUntracked := Default(TEntry);
  finally
    FLock.Release;
  end;
end;

end.
