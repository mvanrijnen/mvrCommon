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
    /// <summary>Host part of a URL (with or without scheme), lower case, up to the first / \ ? # : or @; '' when none.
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
    /// <summary>Loopback, "this network" (0/8), private (RFC 1918), link-local, CGNAT (100.64/10), or IPv6
    /// unspecified/loopback/ULA (fc00::/7)/link-local (fe80::/10); an IPv4-mapped IPv6 address (::ffff:a.b.c.d, also
    /// in hex form) counts as its IPv4 address. Brackets and an IPv6 zone index (%eth0) are allowed. Anything that
    /// does not parse as an address (a host name, 010.0.0.1) is not private.</summary>
    class function IsPrivateAddress(const AAddress: string): Boolean; static;
    /// <summary>Parses canonical dotted IPv4 into 4 bytes. A leading zero is refused: inet_aton reads 010 as octal,
    /// so a check and the socket would disagree on the address.</summary>
    class function TryParseIPv4(const AAddress: string; out AOctets: TArray<Byte>): Boolean; static;
    /// <summary>Parses an IPv6 literal (no brackets; a zone index is dropped) into its 8 words: "::" at most once,
    /// 1-4 hex digits per group, an optional dotted IPv4 tail.</summary>
    class function TryParseIPv6(const AAddress: string; out AWords: TArray<Word>): Boolean; static;
    /// <summary>Is AWords an IPv4-mapped address (::ffff:a.b.c.d)? AOctets = its IPv4 part.</summary>
    class function TryMappedIPv4(const AWords: TArray<Word>; out AOctets: TArray<Byte>): Boolean; static;
    /// <summary>Is AHost an IPv4 or IPv6 literal (IPv6 with or without brackets)?</summary>
    class function IsIpLiteral(const AHost: string): Boolean; static;
    /// <summary>AHost trimmed, without the brackets of an IPv6 literal.</summary>
    class function StripBrackets(const AHost: string): string; static;
  end;

implementation

uses
  System.SysUtils;

const
  cIPv4Parts = 4;
  cIPv4MaxOctet = 255;
  cIPv4MaxDigits = 3;
  cIPv6Words = 8;
  cIPv6MaxHexDigits = 4;
  cIPv6MappedIndex = 5; // ::ffff:a.b.c.d = words 0..4 zero, word 5 = $FFFF
  cIPv6MappedWord = $FFFF;
  cIPv6UlaMask = $FE00; // fc00::/7
  cIPv6UlaPrefix = $FC00;
  cIPv6LinkLocalMask = $FFC0; // fe80::/10
  cIPv6LinkLocalPrefix = $FE80;
  cIPv6LoopbackLast = 1;
  cBitsPerByte = 8;
  cByteMask = $FF;
  cOctetThisNet = 0;
  cOctetPrivateA = 10;
  cOctetLoopback = 127;
  cOctetLinkLocalA = 169;
  cOctetLinkLocalB = 254;
  cOctetPrivateB = 172;
  cOctetPrivateBMin = 16;
  cOctetPrivateBMax = 31;
  cOctetPrivateC = 192;
  cOctetPrivateCB = 168;
  cOctetSharedA = 100; // 100.64.0.0/10 (RFC 6598 shared address space / CGNAT, Tailscale)
  cOctetSharedMask = $C0;
  cOctetSharedPrefix = 64;
  scZoneSeparator = '%';
  scWordSeparator = ':';
  scCompressed = '::';
  scHexPrefix = '$';
  // A browser reads '\' as '/', so it ends the host as well.
  cHostEnds: array[0..3] of Char = ('/', '\', '?', '#');

function IsPrivateIPv4(const AOctets: TArray<Byte>): Boolean;
begin
  Result := (AOctets[0] = cOctetThisNet) or (AOctets[0] = cOctetPrivateA) or (AOctets[0] = cOctetLoopback)
    or ((AOctets[0] = cOctetLinkLocalA) and (AOctets[1] = cOctetLinkLocalB))
    or ((AOctets[0] = cOctetPrivateB) and (AOctets[1] >= cOctetPrivateBMin) and (AOctets[1] <= cOctetPrivateBMax))
    or ((AOctets[0] = cOctetPrivateC) and (AOctets[1] = cOctetPrivateCB))
    or ((AOctets[0] = cOctetSharedA) and ((AOctets[1] and cOctetSharedMask) = cOctetSharedPrefix));
end;

// The 16-bit words of one ':'-separated run ('' = none); a trailing a.b.c.d gives two words.
function TryParseIPv6Run(const ARun: string; const AAllowIPv4Tail: Boolean; out AWords: TArray<Word>): Boolean;
var
  lGroups: TArray<string>;
  lOctets: TArray<Byte>;
  lChar: Char;
  i: Integer;
begin
  Result := False;
  AWords := nil;
  if ARun = '' then
    exit(True);
  lGroups := ARun.Split([scWordSeparator]);
  for i := 0 to High(lGroups) do
  begin
    if AAllowIPv4Tail and (i = High(lGroups)) and lGroups[i].Contains('.') then
    begin
      if not TUrl.TryParseIPv4(lGroups[i], lOctets) then
        exit;
      AWords := AWords + [Word((lOctets[0] shl cBitsPerByte) or lOctets[1]),
        Word((lOctets[2] shl cBitsPerByte) or lOctets[3])];
      Continue;
    end;
    if (lGroups[i] = '') or (Length(lGroups[i]) > cIPv6MaxHexDigits) then
      exit;
    for lChar in lGroups[i] do
    begin
      if not CharInSet(lChar, ['0'..'9', 'a'..'f', 'A'..'F']) then
        exit;
    end;
    AWords := AWords + [Word(StrToInt(scHexPrefix + lGroups[i]))];
  end;
  Result := True;
end;

class function TUrl.Host(const AUrl: string): string;
var
  lRest: string;
  lEnd: Integer;
  lPos: Integer;
  lChar: Char;
begin
  lRest := AUrl;
  lPos := Pos('://', lRest);
  // Only a scheme when nothing ends the host before it (good.example/?u=https://other.example has none).
  if (lPos > 0) and (lRest.IndexOfAny(cHostEnds) = lPos) then
  begin
    lRest := Copy(lRest, lPos + 3, MaxInt);
  end;
  // User info (user:pass@host) is cut off so the real host is checked, not the decoy before the @.
  lEnd := Length(lRest) + 1;
  for lChar in cHostEnds do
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
  lChar: Char;
  lValue: Integer;
  i: Integer;
begin
  Result := False;
  SetLength(AOctets, cIPv4Parts);
  lParts := AAddress.Split(['.']);
  if Length(lParts) <> cIPv4Parts then
    exit;
  for i := 0 to cIPv4Parts - 1 do
  begin
    // Digits only, no leading zero (octal ambiguity), no sign, no spaces.
    if (lParts[i] = '') or (Length(lParts[i]) > cIPv4MaxDigits) then
      exit;
    if (Length(lParts[i]) > 1) and (lParts[i][1] = '0') then
      exit;
    for lChar in lParts[i] do
    begin
      if not CharInSet(lChar, ['0'..'9']) then
        exit;
    end;
    lValue := StrToInt(lParts[i]);
    if lValue > cIPv4MaxOctet then
      exit;
    AOctets[i] := Byte(lValue);
  end;
  Result := True;
end;

class function TUrl.TryParseIPv6(const AAddress: string; out AWords: TArray<Word>): Boolean;
var
  lText: string;
  lPos: Integer;
  lHead: TArray<Word>;
  lTail: TArray<Word>;
  i: Integer;
begin
  Result := False;
  AWords := nil;
  lText := AAddress;
  lPos := lText.IndexOf(scZoneSeparator);
  if lPos >= 0 then
  begin
    lText := lText.Substring(0, lPos);
  end;
  if not lText.Contains(scWordSeparator) then
    exit;
  lPos := lText.IndexOf(scCompressed);
  if lPos >= 0 then
  begin
    if lText.IndexOf(scCompressed, lPos + 1) >= 0 then
      exit; // "::" at most once
    if not TryParseIPv6Run(lText.Substring(0, lPos), False, lHead)
      or not TryParseIPv6Run(lText.Substring(lPos + Length(scCompressed)), True, lTail) then
      exit;
    if Length(lHead) + Length(lTail) > cIPv6Words - 1 then
      exit;
    SetLength(AWords, cIPv6Words);
    for i := 0 to cIPv6Words - 1 do
    begin
      AWords[i] := 0;
    end;
    for i := 0 to High(lHead) do
    begin
      AWords[i] := lHead[i];
    end;
    for i := 0 to High(lTail) do
    begin
      AWords[cIPv6Words - Length(lTail) + i] := lTail[i];
    end;
  end
  else if not TryParseIPv6Run(lText, True, AWords) or (Length(AWords) <> cIPv6Words) then
  begin
    AWords := nil;
    exit;
  end;
  Result := True;
end;

class function TUrl.TryMappedIPv4(const AWords: TArray<Word>; out AOctets: TArray<Byte>): Boolean;
var
  i: Integer;
begin
  Result := False;
  AOctets := nil;
  if Length(AWords) <> cIPv6Words then
    exit;
  for i := 0 to cIPv6MappedIndex - 1 do
  begin
    if AWords[i] <> 0 then
      exit;
  end;
  if AWords[cIPv6MappedIndex] <> cIPv6MappedWord then
    exit;
  SetLength(AOctets, cIPv4Parts);
  AOctets[0] := Byte(AWords[6] shr cBitsPerByte);
  AOctets[1] := Byte(AWords[6] and cByteMask);
  AOctets[2] := Byte(AWords[7] shr cBitsPerByte);
  AOctets[3] := Byte(AWords[7] and cByteMask);
  Result := True;
end;

class function TUrl.StripBrackets(const AHost: string): string;
begin
  Result := AHost.Trim;
  if Result.StartsWith('[') and Result.EndsWith(']') then
  begin
    Result := Result.Substring(1, Length(Result) - 2);
  end;
end;

class function TUrl.IsIpLiteral(const AHost: string): Boolean;
var
  lOctets: TArray<Byte>;
  lWords: TArray<Word>;
  lHost: string;
begin
  lHost := StripBrackets(AHost);
  Result := TryParseIPv4(lHost, lOctets) or TryParseIPv6(lHost, lWords);
end;

class function TUrl.IsLoopbackIPv4(const AAddress: string): Boolean;
var
  lOctets: TArray<Byte>;
begin
  Result := TryParseIPv4(AAddress, lOctets) and (lOctets[0] = 127);
end;

class function TUrl.IsPrivateAddress(const AAddress: string): Boolean;
var
  lHost: string;
  lOctets: TArray<Byte>;
  lWords: TArray<Word>;
  i: Integer;
begin
  lHost := StripBrackets(AAddress);
  if TryParseIPv4(lHost, lOctets) then
    exit(IsPrivateIPv4(lOctets));
  if not TryParseIPv6(lHost, lWords) then
    exit(False);
  // ::ffff:a.b.c.d is an IPv4 client seen through an IPv6 socket.
  if TryMappedIPv4(lWords, lOctets) then
    exit(IsPrivateIPv4(lOctets));
  // :: (unspecified) and ::1 (loopback).
  Result := True;
  for i := 0 to cIPv6Words - 2 do
  begin
    if lWords[i] <> 0 then
      Result := False;
  end;
  if Result and ((lWords[cIPv6Words - 1] = 0) or (lWords[cIPv6Words - 1] = cIPv6LoopbackLast)) then
    exit;
  Result := ((lWords[0] and cIPv6UlaMask) = cIPv6UlaPrefix)
    or ((lWords[0] and cIPv6LinkLocalMask) = cIPv6LinkLocalPrefix);
end;

end.
