unit mvr.Core.Crypto;

{ Small crypto helpers on the platform's own primitives; no third-party code. Cross-platform (Windows: CNG
  BCryptGenRandom; POSIX: /dev/urandom).

  Origin: CoinTrader (Pbkdf2Sha256/SecureRandomBytes in CoinTrader.App.Auth), IPTVGateway
  (SecureRandomBytes/SecureRandomHex in IPTV.Api.Security, IsSamePassword in IPTV.Core.Utils) and RDCManagerX
  (TRdcCrypto.RandomBytes/DeriveKey, WipeBytes, WipeString).

  - SecureRandomBytes raises ECryptoError when the system generator fails; it never falls back to Random.
  - Pbkdf2Sha256 is RFC 8018 PBKDF2 with HMAC-SHA256 (THashSHA2.GetHMACAsBytes). It raises ECryptoError for fewer than
    1 iteration: a wrong setting must not give a weak key.
  - IsSameBytes/IsSameText compare in constant time (for passwords, tokens, MACs).
  - Bcrypt.dll is imported "delayed": a static import would let the loader pick up a planted DLL next to the exe
    before mvr.Win.DllSearch restricts the search path. }

interface

uses
  System.SysUtils;

type
  /// <summary>The system random generator failed.</summary>
  ECryptoError = class(Exception);

  /// <summary>Crypto helpers.</summary>
  TCrypto = class
  public
    /// <summary>ACount cryptographically secure random bytes.</summary>
    class function SecureRandomBytes(const ACount: Integer): TBytes; static;
    /// <summary>ACount secure random bytes as lower-case hex (2 * ACount characters).</summary>
    class function SecureRandomHex(const ACount: Integer): string; static;
    /// <summary>PBKDF2-HMAC-SHA256 of APassword (UTF-8) with ASalt; AKeyLength bytes. Raises ECryptoError when
    /// AIterations is below 1.</summary>
    class function Pbkdf2Sha256(const APassword: string; const ASalt: TBytes; const AIterations: Integer;
      const AKeyLength: Integer = 32): TBytes; static;
    /// <summary>SHA-256 of ABytes as lower-case hex.</summary>
    class function Sha256Hex(const ABytes: TBytes): string; overload; static;
    /// <summary>SHA-256 of AText (UTF-8) as lower-case hex.</summary>
    class function Sha256Hex(const AText: string): string; overload; static;
    /// <summary>Lower-case hex of ABytes.</summary>
    class function ToHex(const ABytes: TBytes): string; static;
    /// <summary>Constant-time comparison (the time does not depend on where the first difference is).</summary>
    class function IsSameBytes(const ALeft, ARight: TBytes): Boolean; static;
    /// <summary>Constant-time comparison of two strings (UTF-8).</summary>
    class function IsSameText(const ALeft, ARight: string): Boolean; static;
    /// <summary>Overwrites the bytes with zeros (secrets in memory).</summary>
    class procedure WipeBytes(var ABytes: TBytes); static;
    /// <summary>Overwrites the characters of a string with zeros and empties it (only when it is not shared).</summary>
    class procedure WipeString(var AText: string); static;
  end;

implementation

uses
  {$IFDEF MSWINDOWS}
  Winapi.Windows,
  {$ENDIF}
  System.Classes,
  System.Hash,
  mvr.Core.Lang;

{$WARN SYMBOL_PLATFORM OFF}

resourcestring
  rsRandomFailed = 'De systeemgenerator voor willekeurige getallen faalde (%s).';
  rsInvalidIterations = 'Ongeldig aantal PBKDF2-iteraties: %d (minimaal 1).';

const
  cHmacSha256Length = 32;
  {$IFDEF MSWINDOWS}
  scBcrypt = 'bcrypt.dll';
  cBcryptUseSystemPreferredRng = $00000002;
  {$ENDIF}
  {$IFDEF POSIX}
  scUrandom = '/dev/urandom';
  {$ENDIF}

{$IFDEF MSWINDOWS}
function BCryptGenRandom(AAlgorithm: THandle; ABuffer: PByte; ACount: ULONG; AFlags: ULONG): Integer; stdcall;
  external scBcrypt name 'BCryptGenRandom' delayed;
{$ENDIF}

class function TCrypto.SecureRandomBytes(const ACount: Integer): TBytes;
{$IFDEF POSIX}
var
  lStream: TFileStream;
{$ENDIF}
{$IFDEF MSWINDOWS}
var
  lStatus: Integer;
{$ENDIF}
begin
  SetLength(Result, ACount);
  if ACount <= 0 then
    exit;
  {$IFDEF MSWINDOWS}
  lStatus := BCryptGenRandom(0, @Result[0], ACount, cBcryptUseSystemPreferredRng);
  if lStatus <> 0 then
    raise ECryptoError.CreateFmt(_(rsRandomFailed), [IntToHex(lStatus, 8)]);
  {$ENDIF}
  {$IFDEF POSIX}
  lStream := nil;
  try
    lStream := TFileStream.Create(scUrandom, fmOpenRead or fmShareDenyNone);
    lStream.ReadBuffer(Result[0], ACount);
  finally
    FreeAndNil(lStream);
  end;
  {$ENDIF}
end;

class function TCrypto.ToHex(const ABytes: TBytes): string;
var
  i: Integer;
begin
  Result := '';
  for i := 0 to High(ABytes) do
  begin
    Result := Result + LowerCase(IntToHex(ABytes[i], 2));
  end;
end;

class function TCrypto.SecureRandomHex(const ACount: Integer): string;
var
  lBytes: TBytes;
begin
  lBytes := SecureRandomBytes(ACount);
  try
    Result := ToHex(lBytes);
  finally
    WipeBytes(lBytes);
  end;
end;

class function TCrypto.Pbkdf2Sha256(const APassword: string; const ASalt: TBytes; const AIterations,
  AKeyLength: Integer): TBytes;
var
  lPassword: TBytes;
  lBlock: TBytes;
  lU: TBytes;
  lT: TBytes;
  lBlockIndex: Cardinal;
  lOffset: Integer;
  lCount: Integer;
  i: Integer;
  j: Integer;
begin
  if AIterations < 1 then
  begin
    raise ECryptoError.CreateFmt(_(rsInvalidIterations), [AIterations]);
  end;
  SetLength(Result, AKeyLength);
  lPassword := TEncoding.UTF8.GetBytes(APassword);
  try
    lOffset := 0;
    lBlockIndex := 1;
    while lOffset < AKeyLength do
    begin
      // U1 = HMAC(P, S || INT(i)); Ui = HMAC(P, Ui-1); T = U1 xor ... xor Uc
      lBlock := Copy(ASalt);
      SetLength(lBlock, Length(ASalt) + 4);
      lBlock[Length(ASalt)] := Byte(lBlockIndex shr 24);
      lBlock[Length(ASalt) + 1] := Byte(lBlockIndex shr 16);
      lBlock[Length(ASalt) + 2] := Byte(lBlockIndex shr 8);
      lBlock[Length(ASalt) + 3] := Byte(lBlockIndex);
      lU := THashSHA2.GetHMACAsBytes(lBlock, lPassword, THashSHA2.TSHA2Version.SHA256);
      lT := Copy(lU);
      for i := 2 to AIterations do
      begin
        lU := THashSHA2.GetHMACAsBytes(lU, lPassword, THashSHA2.TSHA2Version.SHA256);
        for j := 0 to cHmacSha256Length - 1 do
        begin
          lT[j] := lT[j] xor lU[j];
        end;
      end;
      lCount := AKeyLength - lOffset;
      if lCount > cHmacSha256Length then
      begin
        lCount := cHmacSha256Length;
      end;
      Move(lT[0], Result[lOffset], lCount);
      Inc(lOffset, lCount);
      Inc(lBlockIndex);
    end;
  finally
    WipeBytes(lPassword);
    WipeBytes(lU);
    WipeBytes(lT);
  end;
end;

class function TCrypto.Sha256Hex(const ABytes: TBytes): string;
var
  lHash: THashSHA2;
begin
  lHash := THashSHA2.Create(THashSHA2.TSHA2Version.SHA256);
  lHash.Update(ABytes);
  Result := ToHex(lHash.HashAsBytes);
end;

class function TCrypto.Sha256Hex(const AText: string): string;
begin
  Result := LowerCase(THashSHA2.GetHashString(AText, THashSHA2.TSHA2Version.SHA256));
end;

class function TCrypto.IsSameBytes(const ALeft, ARight: TBytes): Boolean;
var
  lDiff: Integer;
  i: Integer;
begin
  lDiff := Length(ALeft) xor Length(ARight);
  for i := 0 to High(ALeft) do
  begin
    // Compare against the other array cyclically, so the loop length only depends on ALeft.
    if Length(ARight) > 0 then
    begin
      lDiff := lDiff or (ALeft[i] xor ARight[i mod Length(ARight)]);
    end;
  end;
  Result := lDiff = 0;
end;

class function TCrypto.IsSameText(const ALeft, ARight: string): Boolean;
begin
  Result := IsSameBytes(TEncoding.UTF8.GetBytes(ALeft), TEncoding.UTF8.GetBytes(ARight));
end;

class procedure TCrypto.WipeBytes(var ABytes: TBytes);
begin
  if Length(ABytes) > 0 then
  begin
    FillChar(ABytes[0], Length(ABytes), 0);
  end;
  ABytes := nil;
end;

class procedure TCrypto.WipeString(var AText: string);
begin
  // UniqueString: never overwrite a literal or another variable that shares the buffer.
  if AText <> '' then
  begin
    UniqueString(AText);
    FillChar(PChar(AText)^, Length(AText) * SizeOf(Char), 0);
  end;
  AText := '';
end;

end.
