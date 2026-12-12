unit mvr.Core.Url;

{ Small URL and address safety checks. Cross-platform (RTL only).

  Origin: RDCManagerX (RdcmX.NetSafety: RdcUrlHost, RdcHasUnsafeUrlChars, RdcIsValidLoopbackAddress),
  DesktopIconKeeper (IsAllowedDownloadUrl) and IPTVGateway (IsPrivateAddress in IPTV.Api.Security).

  Use IsSafeHttpsUrl before handing a URL from outside (a server, a config file) to the shell: ShellExecute on
  anything else can start a program. }

interface

type
  /// <summary>URL helpers.</summary>
  TUrl = class
  public
    const
      scHttps = 'https://';
      scHttp = 'http://';
    /// <summary>Host part of a URL (with or without scheme), lower case, up to the first / ? # : or @; '' when none.
    /// IPv6 literals in brackets are returned with their brackets.</summary>
    class function Host(const AUrl: string): string; static;
    /// <summary>Contains control characters, spaces or characters that mean something to the shell or in HTML.</summary>
    class function HasUnsafeChars(const AText: string): Boolean; static;
    /// <summary>An https URL with a host, no user info and no unsafe characters.</summary>
    class function IsSafeHttpsUrl(const AUrl: string): Boolean; static;
    /// <summary>Is the host of AUrl equal to AHost or one of its subdomains (case-insensitive)?</summary>
    class function IsHostOrSubdomain(const AUrl, AHost: string): Boolean; static;
    /// <summary>IPv4 in 127.0.0.0/8 in canonical notation (no leading zeros, no 0.0.0.0).</summary>
    class function IsLoopbackIPv4(const AAddress: string): Boolean; static;
    /// <summary>Loopback, private (RFC 1918), link-local, CGNAT (100.64/10) or IPv6 loopback/ULA/link-local.</summary>
    class function IsPrivateAddress(const AAddress: string): Boolean; static;
    /// <summary>Parses canonical dotted IPv4 into 4 bytes.</summary>
    class function TryParseIPv4(const AAddress: string; out AOctets: TArray<Byte>): Boolean; static;
  end;

implementation

uses
  System.SysUtils;

const
  cIPv4Parts = 4;
  scIPv6Loopback = '::1';
  scIPv4MappedPrefix = '::ffff:';
  scIPv6UlaPrefixes: array[0..1] of string = ('fc', 'fd');
  scIPv6LinkLocalPrefix = 'fe80:';

class function TUrl.Host(const AUrl: string): string;
var
  lRest: string;
  lEnd: Integer;
  lPos: Integer;
  lChar: Char;
begin
  lRest := AUrl;
  lPos := Pos('://', lRest);
  if lPos > 0 then
  begin
    lRest := Copy(lRest, lPos + 3, MaxInt);
  end;
  // User info (user:pass@host) is cut off so the real host is checked, not the decoy before the @.
  lEnd := Length(lRest) + 1;
  for lChar in ['/', '?', '#'] do
  begin
    lPos := Pos(lChar, lRest);
    if (lPos > 0) and (lPos < lEnd) then
    begin
      lEnd := lPos;
    end;
  end;
  lRest := Copy(lRest, 1, lEnd - 1);
  lPos := LastDelimiter('@', lRest);
  if lPos > 0 then
  begin
    lRest := Copy(lRest, lPos + 1, MaxInt);
  end;
  if lRest.StartsWith('[') then
  begin
    lPos := Pos(']', lRest);
    if lPos > 0 then
      exit(LowerCase(Copy(lRest, 1, lPos)));
    exit('');
  end;
  lPos := Pos(':', lRest);
  if lPos > 0 then
  begin
    lRest := Copy(lRest, 1, lPos - 1);
  end;
  Result := LowerCase(lRest);
end;

class function TUrl.HasUnsafeChars(const AText: string): Boolean;
var
  lChar: Char;
begin
  for lChar in AText do
  begin
    if (Ord(lChar) <= 32) or (Ord(lChar) = 127) or CharInSet(lChar, ['"', '<', '>', '^', '`', '{', '|', '}', '\']) then
      exit(True);
  end;
  Result := False;
end;

class function TUrl.IsSafeHttpsUrl(const AUrl: string): Boolean;
var
  lAuthority: string;
  lRest: string;
  lEnd: Integer;
begin
  Result := AUrl.StartsWith(scHttps, True) and not HasUnsafeChars(AUrl) and (Host(AUrl) <> '');
  if not Result then
    exit;
  lRest := Copy(AUrl, Length(scHttps) + 1, MaxInt);
  lEnd := Length(lRest) + 1;
  if Pos('/', lRest) > 0 then
  begin
    lEnd := Pos('/', lRest);
  end;
  lAuthority := Copy(lRest, 1, lEnd - 1);
  Result := not lAuthority.Contains('@');
end;

class function TUrl.IsHostOrSubdomain(const AUrl, AHost: string): Boolean;
var
  lHost: string;
begin
  lHost := Host(AUrl);
  Result := (lHost <> '') and (SameText(lHost, AHost) or lHost.EndsWith('.' + LowerCase(AHost)));
end;

class function TUrl.TryParseIPv4(const AAddress: string; out AOctets: TArray<Byte>): Boolean;
var
  lParts: TArray<string>;
  lValue: Integer;
  i: Integer;
begin
  SetLength(AOctets, cIPv4Parts);
  lParts := AAddress.Split(['.']);
  Result := Length(lParts) = cIPv4Parts;
  if not Result then
    exit;
  for i := 0 to cIPv4Parts - 1 do
  begin
    // lParts[i] = IntToStr(lValue): no leading zeros (octal ambiguity), no sign, no spaces.
    if not TryStrToInt(lParts[i], lValue) or (lValue < 0) or (lValue > 255) or (lParts[i] <> IntToStr(lValue)) then
      exit(False);
    AOctets[i] := lValue;
  end;
end;

class function TUrl.IsLoopbackIPv4(const AAddress: string): Boolean;
var
  lOctets: TArray<Byte>;
begin
  Result := TryParseIPv4(AAddress, lOctets) and (lOctets[0] = 127);
end;

class function TUrl.IsPrivateAddress(const AAddress: string): Boolean;
var
  lAddress: string;
  lOctets: TArray<Byte>;
  lPrefix: string;
begin
  lAddress := LowerCase(Trim(AAddress));
  if lAddress.StartsWith('[') and lAddress.EndsWith(']') then
  begin
    lAddress := Copy(lAddress, 2, Length(lAddress) - 2);
  end;
  if lAddress.StartsWith(scIPv4MappedPrefix) then
  begin
    lAddress := Copy(lAddress, Length(scIPv4MappedPrefix) + 1, MaxInt);
  end;
  if TryParseIPv4(lAddress, lOctets) then
  begin
    Result := (lOctets[0] = 127) or (lOctets[0] = 10)
      or ((lOctets[0] = 172) and (lOctets[1] >= 16) and (lOctets[1] <= 31))
      or ((lOctets[0] = 192) and (lOctets[1] = 168))
      or ((lOctets[0] = 169) and (lOctets[1] = 254))
      or ((lOctets[0] = 100) and (lOctets[1] >= 64) and (lOctets[1] <= 127));
    exit;
  end;
  if not lAddress.Contains(':') then
    exit(False);
  if (lAddress = scIPv6Loopback) or lAddress.StartsWith(scIPv6LinkLocalPrefix) then
    exit(True);
  for lPrefix in scIPv6UlaPrefixes do
  begin
    if lAddress.StartsWith(lPrefix) and (Pos(':', lAddress) = 5) then
      exit(True);
  end;
  Result := False;
end;

end.
