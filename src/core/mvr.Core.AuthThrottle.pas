unit mvr.Core.AuthThrottle;

{ Rate limiting of failed logins per key (surface + client address). After MaxFailures failures within the window
  every request with that key is refused (HTTP 429) for the lockout time. A client that logs in correctly never
  notices it: a success clears its counter. Cross-platform (RTL only).

  Origin: IPTVGateway (IPTV.Api.AuthThrottle) and CoinTrader (the login lockout of CoinTrader.App.Auth).

  - Times come from a monotonic clock (mvr.Core.Time.MonotonicMs, injectable for tests), so a DST switch or a
    clock change cannot stretch or shorten a lockout.
  - The table is capped (MaxEntries): stale entries go first, then counting entries (oldest window first);
    blocked keys are never dropped, so a flood of fresh addresses cannot lift a lockout.
  - X-Forwarded-For is only believed from TrustedProxies, walked right to left (each proxy appends the address it
    saw; the left part can be forged by the client).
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
    FTrustedProxies: TArray<string>;
    FMaxFailures: Integer;
    FWindowMs: UInt64;
    FLockoutMs: UInt64;
    FMaxEntries: Integer;
    FClock: TMonotonicClock;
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
    /// <summary>Is the request from the local network (private client address, and when an untrusted LAN peer
    /// forwards for someone, the forwarded hop must be private too)?</summary>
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
/// <summary>The address used in a key: IPv4 as is, IPv6 as its /64 prefix ("2001:db8:1:2::/64").</summary>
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
  cIPv6Groups = 8;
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

function ClientAddressKey(const AAddress: string): string;
var
  lAddress: string;
  lHalves: TArray<string>;
  lLeft: TArray<string>;
  lRight: TArray<string>;
  lGroups: TArray<string>;
  i: Integer;
begin
  lAddress := LowerCase(AAddress.Trim);
  if lAddress.StartsWith('[') and lAddress.EndsWith(']') then
  begin
    lAddress := Copy(lAddress, 2, Length(lAddress) - 2);
  end;
  // A zone index (fe80::1%eth0) is not part of the address.
  if Pos('%', lAddress) > 0 then
  begin
    lAddress := Copy(lAddress, 1, Pos('%', lAddress) - 1);
  end;
  if not lAddress.Contains(':') or lAddress.Contains('.') then
    exit(lAddress);
  // Expand "::" so the first four groups are known.
  lHalves := lAddress.Split(['::']);
  if Length(lHalves) > 2 then
    exit(lAddress);
  lLeft := nil;
  lRight := nil;
  if (Length(lHalves) >= 1) and (lHalves[0] <> '') then
  begin
    lLeft := lHalves[0].Split([':']);
  end;
  if (Length(lHalves) = 2) and (lHalves[1] <> '') then
  begin
    lRight := lHalves[1].Split([':']);
  end;
  SetLength(lGroups, cIPv6Groups);
  for i := 0 to cIPv6Groups - 1 do
  begin
    lGroups[i] := '0';
  end;
  for i := 0 to Min(High(lLeft), cIPv6Groups - 1) do
  begin
    lGroups[i] := lLeft[i];
  end;
  for i := 0 to High(lRight) do
  begin
    if cIPv6Groups - Length(lRight) + i >= 0 then
    begin
      lGroups[cIPv6Groups - Length(lRight) + i] := lRight[i];
    end;
  end;
  Result := '';
  for i := 0 to cIPv6PrefixGroups - 1 do
  begin
    // Leading zeros dropped so 2001:0db8 and 2001:db8 give the same key.
    if i > 0 then
    begin
      Result := Result + ':';
    end;
    Result := Result + LowerCase(IntToHex(StrToIntDef('$' + lGroups[i], 0), 1));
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
    // 3) Full of blocked keys: the new key is not tracked.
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
    Result := FEntries.TryGetValue(AKey, lEntry) and (lEntry.BlockedUntilMs > lNowMs);
    if Result then
    begin
      ARetryAfterSec := Max(1, Integer((lEntry.BlockedUntilMs - lNowMs + cMsPerSec - 1) div cMsPerSec));
    end;
  finally
    FLock.Release;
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
    if not FEntries.ContainsKey(AKey) and not MakeRoomLocked(lNowMs) then
      exit;
    if not FEntries.TryGetValue(AKey, lEntry) or (lEntry.WindowStartMs + FWindowMs < lNowMs) then
    begin
      lEntry.Failures := 0;
      lEntry.WindowStartMs := lNowMs;
      lEntry.BlockedUntilMs := 0;
    end;
    Inc(lEntry.Failures);
    if lEntry.Failures >= FMaxFailures then
    begin
      lEntry.BlockedUntilMs := lNowMs + FLockoutMs;
      // A new window starts after the lockout.
      lEntry.Failures := 0;
      lEntry.WindowStartMs := lEntry.BlockedUntilMs;
    end;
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
begin
  Result := False;
  FLock.Acquire;
  try
    for lItem in FTrustedProxies do
    begin
      if SameText(lItem, AIp) then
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
      lHop := lHops[i].Trim;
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
  lHops: TArray<string>;
  i: Integer;
begin
  Result := TUrl.IsPrivateAddress(ClientAddress(ARemoteIp, AForwardedFor));
  if not Result or IsTrustedProxy(ARemoteIp.Trim) or (AForwardedFor.Trim = '') then
    exit;
  // A LAN peer that forwards for someone (a reverse proxy not listed as trusted): the hop it received the request
  // from must be local too.
  lHops := AForwardedFor.Split([scForwardedSeparator]);
  for i := High(lHops) downto Low(lHops) do
  begin
    if lHops[i].Trim <> '' then
      exit(TUrl.IsPrivateAddress(lHops[i].Trim));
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
  finally
    FLock.Release;
  end;
end;

end.
