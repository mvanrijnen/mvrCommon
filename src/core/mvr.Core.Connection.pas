unit mvr.Core.Connection;

{ A client connection over TCP, with TLS when asked, for protocols other than HTTP (use mvr.Core.Http for that).
  Cross-platform, and without third-party code: TLS comes from the system.

  - Windows: SChannel (secur32.dll), with TLS 1.2.
  - Linux: OpenSSL 3 or 1.1, loaded when the first secure connection opens. A connection fails with
    TConnectionFailure.Secure when it is not installed. Indy in Delphi 13 only knows OpenSSL 1.0, which
    systems no longer have.
  - The certificate must be valid and must be that of the host, unless IsCertificateIgnored is set.
  - One thread at a time uses a connection. Only Abort may come from another thread: it ends a Read or Write that is
    waiting. The owner must keep the connection alive during that call.
  - Messages are Dutch source texts; use Failure to choose texts of your own. }

interface

uses
  System.SysUtils;

type
  {$SCOPEDENUMS ON}
  /// <summary>Why a connection failed. NotFound = the name of the host does not exist; Refused = nothing answers
  /// there; Certificate = the certificate is not valid for this host; Secure = TLS did not work for another reason;
  /// Closed = the connection broke or was aborted.</summary>
  TConnectionFailure = (NotFound, Refused, TimedOut, Certificate, Secure, Closed);
  {$SCOPEDENUMS OFF}

  /// <summary>A connection could not be made, or broke.</summary>
  EConnectionError = class(Exception)
  private
    FFailure: TConnectionFailure;
  public
    /// <summary>AMessage is for the user.</summary>
    constructor Create(const AFailure: TConnectionFailure; const AMessage: string);
    property Failure: TConnectionFailure read FFailure;
  end;

  /// <summary>Where to connect to, and how.</summary>
  TConnectionOptions = record
    /// <summary>A name or an IP address.</summary>
    Host: string;
    Port: Word;
    /// <summary>TLS from the first byte.</summary>
    IsSecure: Boolean;
    /// <summary>Accepts any certificate: nobody can read along, but the other side can be anybody.</summary>
    IsCertificateIgnored: Boolean;
    ConnectTimeoutMs: Integer;
    /// <summary>How long one Read or Write may wait without any progress.</summary>
    IdleTimeoutMs: Integer;
    /// <summary>With time limits of 15 and 30 seconds.</summary>
    constructor Create(const AHost: string; const APort: Word; const AIsSecure: Boolean);
  end;

  /// <summary>The TLS part of a connection; one per platform, internal.</summary>
  TSecureLayer = class abstract
  public
    /// <summary>At least one byte, or 0 when the other side closed the connection.</summary>
    function Read(var ABuffer; const ACount: Integer): Integer; virtual; abstract;
    /// <summary>Sends everything.</summary>
    procedure Write(const ABuffer; const ACount: Integer); virtual; abstract;
  end;

  /// <summary>An open connection. EConnectionError when something fails.</summary>
  TNetConnection = class
  private
    FOptions: TConnectionOptions;
    FSocket: NativeInt;
    FSecure: TSecureLayer;
    FIsAborted: Boolean;
    procedure Connect;
    procedure CloseSocket;
    procedure SetTimeouts;
    function RawRead(var ABuffer; const ACount: Integer): Integer;
    procedure RawWrite(const ABuffer; const ACount: Integer);
    procedure RaiseLast(const ACode: Integer);
  public
    /// <summary>Connects; tries every address of the host.</summary>
    constructor Create(const AOptions: TConnectionOptions);
    destructor Destroy; override;
    /// <summary>Waits for data and returns how many bytes there were, at most ACount; 0 = the other side closed the
    /// connection.</summary>
    function Read(var ABuffer; const ACount: Integer): Integer;
    /// <summary>Sends everything.</summary>
    procedure Write(const ABytes: TBytes);
    /// <summary>Breaks the connection; the only method that another thread may call.</summary>
    procedure Abort;
  end;

implementation

uses
  {$IFDEF MSWINDOWS}
  Winapi.Windows,
  Winapi.Winsock2,
  {$ENDIF}
  {$IFDEF POSIX}
  Posix.Base,
  Posix.Dlfcn,
  Posix.Errno,
  Posix.Fcntl,
  Posix.NetDB,
  Posix.Signal,
  Posix.SysSocket,
  Posix.SysTime,
  Posix.Unistd,
  System.SyncObjs,
  {$ENDIF}
  System.Math,
  mvr.Core.Lang,
  mvr.Core.Time;

{$WARN SYMBOL_PLATFORM OFF}

resourcestring
  rsNotFound = 'De server %s bestaat niet';
  rsRefused = 'Er is geen verbinding te maken met %s, poort %d';
  rsTimedOut = '%s antwoordde niet binnen %d seconden';
  rsClosed = 'De verbinding met %s is verbroken';
  rsBadCertificate = 'Het certificaat van %s klopt niet: %s';
  rsSecureFailed = 'Geen beveiligde verbinding met %s: %s';
  rsNoOpenSsl = 'OpenSSL ontbreekt op dit systeem';

const
  cNoSocket = -1;
  cMsPerSec = 1000;
  // Room for a whole TLS record (16 KB) with its header, twice.
  cBufferSize = 40 * 1024;

{ EConnectionError }

constructor EConnectionError.Create(const AFailure: TConnectionFailure; const AMessage: string);
begin
  inherited Create(AMessage);
  FFailure := AFailure;
end;

{ TConnectionOptions }

constructor TConnectionOptions.Create(const AHost: string; const APort: Word; const AIsSecure: Boolean);
const
  cConnectMs = 15000;
  cIdleMs = 30000;
begin
  Self := Default(TConnectionOptions);
  Host := AHost;
  Port := APort;
  IsSecure := AIsSecure;
  ConnectTimeoutMs := cConnectMs;
  IdleTimeoutMs := cIdleMs;
end;

{$IFDEF MSWINDOWS}
{ TSChannelLayer }

type
  TSecHandle = record
    Lower: NativeUInt;
    Upper: NativeUInt;
  end;
  PSecHandle = ^TSecHandle;

  TSecBuffer = record
    Size: Cardinal;
    Kind: Cardinal;
    Data: PByte;
  end;

  TSecBufferDesc = record
    Version: Cardinal;
    Count: Cardinal;
    Buffers: ^TSecBuffer;
  end;
  PSecBufferDesc = ^TSecBufferDesc;

  TSChannelCred = record
    Version: Cardinal;
    CredCount: Cardinal;
    Creds: Pointer;
    RootStore: Pointer;
    MapperCount: Cardinal;
    Mappers: Pointer;
    AlgorithmCount: Cardinal;
    Algorithms: Pointer;
    EnabledProtocols: Cardinal;
    MinCipherStrength: Cardinal;
    MaxCipherStrength: Cardinal;
    SessionLifespan: Cardinal;
    Flags: Cardinal;
    CredFormat: Cardinal;
  end;

  TStreamSizes = record
    Header: Cardinal;
    Trailer: Cardinal;
    MaxMessage: Cardinal;
    BufferCount: Cardinal;
    BlockSize: Cardinal;
  end;

  TSChannelLayer = class(TSecureLayer)
  private
    FOwner: TNetConnection;
    FCredentials: TSecHandle;
    FHasCredentials: Boolean;
    FContext: TSecHandle;
    FHasContext: Boolean;
    FSizes: TStreamSizes;
    // Bytes from the network that are not decrypted yet.
    FRaw: TBytes;
    FRawCount: Integer;
    FPlain: TBytes;
    FPlainStart: Integer;
    FPlainCount: Integer;
    FIsClosed: Boolean;
    procedure Fail(const AStatus: Integer);
    procedure Receive;
    procedure KeepLast(const ACount: Integer);
    procedure Handshake;
    procedure Decrypt;
  public
    constructor Create(const AOwner: TNetConnection);
    destructor Destroy; override;
    function Read(var ABuffer; const ACount: Integer): Integer; override;
    procedure Write(const ABuffer; const ACount: Integer); override;
  end;

const
  scSecur32 = 'secur32.dll';
  scSChannel = 'Microsoft Unified Security Protocol Provider';
  cCredOutbound = 2;
  cSChannelCredVersion = 4;
  cProtocolTls12Client = $00000800;
  cCredNoServerNameCheck = $00000004;
  cCredManualValidation = $00000008;
  cCredNoDefaultCreds = $00000010;
  cCredAutoValidation = $00000020;
  cCredStrongCrypto = $00400000;
  // Replay and sequence detection, confidentiality, memory from SChannel, a stream.
  cContextFlags = $00000004 or $00000008 or $00000010 or $00000100 or $00008000;
  cContextManualValidation = $00080000;
  cNativeData = $00000010;
  cBufferEmpty = 0;
  cBufferData = 1;
  cBufferToken = 2;
  cBufferExtra = 5;
  cBufferTrailer = 6;
  cBufferHeader = 7;
  cAttributeStreamSizes = 4;
  cStatusOk = 0;
  cStatusContinue = Integer($00090312);
  cStatusContextExpired = Integer($00090317);
  cStatusIncompleteCredentials = Integer($00090320);
  cStatusIncompleteMessage = Integer($80090318);
  cStatusWrongPrincipal = Integer($80090322);
  cStatusUntrustedRoot = Integer($80090325);
  cStatusCertUnknown = Integer($80090327);
  cStatusCertExpired = Integer($80090328);
  cStatusCertFirst = Integer($800B0100);
  cStatusCertLast = Integer($800B0114);

function AcquireCredentialsHandleW(APrincipal, APackage: PWideChar; AUse: Cardinal; ALogonId, AAuthData, AGetKey,
  AGetKeyArgument: Pointer; var VCredential: TSecHandle; out AExpiry: Int64): Integer; stdcall;
  external scSecur32 delayed;
function FreeCredentialsHandle(var VCredential: TSecHandle): Integer; stdcall; external scSecur32 delayed;
function InitializeSecurityContextW(ACredential, AContext: PSecHandle; ATarget: PWideChar; ARequest, AReserved1,
  ADataRep: Cardinal; AInput: PSecBufferDesc; AReserved2: Cardinal; ANewContext: PSecHandle; AOutput: PSecBufferDesc;
  out AAttributes: Cardinal; out AExpiry: Int64): Integer; stdcall; external scSecur32 delayed;
function DeleteSecurityContext(var VContext: TSecHandle): Integer; stdcall; external scSecur32 delayed;
function QueryContextAttributesW(var VContext: TSecHandle; AAttribute: Cardinal; ABuffer: Pointer): Integer; stdcall;
  external scSecur32 delayed;
function EncryptMessage(var VContext: TSecHandle; AQuality: Cardinal; var VMessage: TSecBufferDesc; ASequence:
  Cardinal): Integer; stdcall; external scSecur32 delayed;
function DecryptMessage(var VContext: TSecHandle; var VMessage: TSecBufferDesc; ASequence: Cardinal; AQuality:
  Pointer): Integer; stdcall; external scSecur32 delayed;
function FreeContextBuffer(ABuffer: Pointer): Integer; stdcall; external scSecur32 delayed;

function SecBuffer(const AKind: Cardinal; const AData: PByte; const ASize: Integer): TSecBuffer;
begin
  Result.Kind := AKind;
  Result.Data := AData;
  Result.Size := ASize;
end;

constructor TSChannelLayer.Create(const AOwner: TNetConnection);
var
  lCred: TSChannelCred;
  lExpiry: Int64;
  lStatus: Integer;
begin
  inherited Create;
  FOwner := AOwner;
  SetLength(FRaw, cBufferSize);
  SetLength(FPlain, cBufferSize);
  lCred := Default(TSChannelCred);
  lCred.Version := cSChannelCredVersion;
  lCred.EnabledProtocols := cProtocolTls12Client;
  lCred.Flags := cCredNoDefaultCreds or cCredStrongCrypto;
  if AOwner.FOptions.IsCertificateIgnored then
  begin
    lCred.Flags := lCred.Flags or cCredManualValidation or cCredNoServerNameCheck;
  end
  else
  begin
    lCred.Flags := lCred.Flags or cCredAutoValidation;
  end;
  lStatus := AcquireCredentialsHandleW(nil, scSChannel, cCredOutbound, nil, @lCred, nil, nil, FCredentials, lExpiry);
  if lStatus <> cStatusOk then
  begin
    Fail(lStatus);
  end;
  FHasCredentials := True;
  Handshake;
  lStatus := QueryContextAttributesW(FContext, cAttributeStreamSizes, @FSizes);
  if lStatus <> cStatusOk then
  begin
    Fail(lStatus);
  end;
end;

destructor TSChannelLayer.Destroy;
begin
  if FHasContext then
  begin
    DeleteSecurityContext(FContext);
  end;
  if FHasCredentials then
  begin
    FreeCredentialsHandle(FCredentials);
  end;
  inherited;
end;

procedure TSChannelLayer.Fail(const AStatus: Integer);
begin
  case AStatus of
    cStatusWrongPrincipal, cStatusUntrustedRoot, cStatusCertUnknown, cStatusCertExpired,
    cStatusCertFirst..cStatusCertLast:
      raise EConnectionError.Create(TConnectionFailure.Certificate, Format(_(rsBadCertificate),
        [FOwner.FOptions.Host, SysErrorMessage(Cardinal(AStatus))]));
  else
    raise EConnectionError.Create(TConnectionFailure.Secure, Format(_(rsSecureFailed),
      [FOwner.FOptions.Host, SysErrorMessage(Cardinal(AStatus))]));
  end;
end;

// Adds what the network has to FRaw.
procedure TSChannelLayer.Receive;
var
  lCount: Integer;
begin
  if FRawCount = Length(FRaw) then
  begin
    SetLength(FRaw, Length(FRaw) * 2);
  end;
  lCount := FOwner.RawRead(FRaw[FRawCount], Length(FRaw) - FRawCount);
  if lCount = 0 then
    raise EConnectionError.Create(TConnectionFailure.Closed, Format(_(rsClosed), [FOwner.FOptions.Host]));
  Inc(FRawCount, lCount);
end;

// Only the last ACount bytes of FRaw are not handled yet.
procedure TSChannelLayer.KeepLast(const ACount: Integer);
begin
  if (ACount > 0) and (ACount < FRawCount) then
  begin
    Move(FRaw[FRawCount - ACount], FRaw[0], ACount);
  end;
  FRawCount := ACount;
end;

procedure TSChannelLayer.Handshake;
var
  lIn: array [0 .. 1] of TSecBuffer;
  lOut: TSecBuffer;
  lInDesc: TSecBufferDesc;
  lOutDesc: TSecBufferDesc;
  lInput: PSecBufferDesc;
  lOldContext: PSecHandle;
  lFlags: Cardinal;
  lAttributes: Cardinal;
  lExpiry: Int64;
  lStatus: Integer;
  lHasAskedAgain: Boolean;
begin
  lFlags := cContextFlags;
  if FOwner.FOptions.IsCertificateIgnored then
  begin
    lFlags := lFlags or cContextManualValidation;
  end;
  lHasAskedAgain := False;
  lInput := nil;
  lOldContext := nil;
  repeat
    if FHasContext then
    begin
      lIn[0] := SecBuffer(cBufferToken, @FRaw[0], FRawCount);
      lIn[1] := SecBuffer(cBufferEmpty, nil, 0);
      lInDesc.Version := 0;
      lInDesc.Count := 2;
      lInDesc.Buffers := @lIn[0];
      lInput := @lInDesc;
      lOldContext := @FContext;
    end;
    lOut := SecBuffer(cBufferToken, nil, 0);
    lOutDesc.Version := 0;
    lOutDesc.Count := 1;
    lOutDesc.Buffers := @lOut;
    lStatus := InitializeSecurityContextW(@FCredentials, lOldContext, PChar(FOwner.FOptions.Host), lFlags, 0,
      cNativeData, lInput, 0, @FContext, @lOutDesc, lAttributes, lExpiry);
    if lStatus = cStatusIncompleteMessage then
    begin
      Receive;
      continue;
    end;
    try
      if (lStatus >= 0) and (lOut.Size > 0) then
      begin
        FOwner.RawWrite(lOut.Data^, lOut.Size);
      end;
    finally
      if lOut.Data <> nil then
      begin
        FreeContextBuffer(lOut.Data);
      end;
    end;
    if (lStatus = cStatusIncompleteCredentials) and not lHasAskedAgain then
    begin
      // The server would like a certificate of the client; go on without one.
      lHasAskedAgain := True;
      continue;
    end;
    if (lStatus <> cStatusOk) and (lStatus <> cStatusContinue) then
    begin
      Fail(lStatus);
    end;
    if FHasContext and (lIn[1].Kind = cBufferExtra) then
    begin
      KeepLast(lIn[1].Size);
    end
    else
    begin
      KeepLast(0);
    end;
    FHasContext := True;
    if (lStatus = cStatusContinue) and (FRawCount = 0) then
    begin
      Receive;
    end;
  until lStatus = cStatusOk;
end;

procedure TSChannelLayer.Decrypt;
var
  lBuffers: array [0 .. 3] of TSecBuffer;
  lDesc: TSecBufferDesc;
  lStatus: Integer;
  lExtra: Integer;
  i: Integer;
begin
  FPlainStart := 0;
  FPlainCount := 0;
  lBuffers[0] := SecBuffer(cBufferData, @FRaw[0], FRawCount);
  for i := 1 to High(lBuffers) do
  begin
    lBuffers[i] := SecBuffer(cBufferEmpty, nil, 0);
  end;
  lDesc.Version := 0;
  lDesc.Count := Length(lBuffers);
  lDesc.Buffers := @lBuffers[0];
  lStatus := cStatusIncompleteMessage;
  if FRawCount > 0 then
  begin
    lStatus := DecryptMessage(FContext, lDesc, 0, nil);
  end;
  if lStatus = cStatusIncompleteMessage then
  begin
    Receive;
    exit;
  end;
  if lStatus = cStatusContextExpired then
  begin
    FIsClosed := True;
    exit;
  end;
  if lStatus <> cStatusOk then
  begin
    Fail(lStatus);
  end;
  lExtra := 0;
  for i := 0 to High(lBuffers) do
  begin
    if lBuffers[i].Kind = cBufferExtra then
    begin
      lExtra := lBuffers[i].Size;
    end
    else if (lBuffers[i].Kind = cBufferData) and (lBuffers[i].Size > 0) then
    begin
      FPlainCount := lBuffers[i].Size;
      if FPlainCount > Length(FPlain) then
      begin
        SetLength(FPlain, FPlainCount);
      end;
      Move(lBuffers[i].Data^, FPlain[0], FPlainCount);
    end;
  end;
  KeepLast(lExtra);
end;

function TSChannelLayer.Read(var ABuffer; const ACount: Integer): Integer;
begin
  while (FPlainCount = 0) and not FIsClosed do
  begin
    Decrypt;
  end;
  Result := Min(ACount, FPlainCount);
  if Result > 0 then
  begin
    Move(FPlain[FPlainStart], ABuffer, Result);
  end;
  Inc(FPlainStart, Result);
  Dec(FPlainCount, Result);
end;

procedure TSChannelLayer.Write(const ABuffer; const ACount: Integer);
var
  lSource: PByte;
  lLeft: Integer;
  lCount: Integer;
  lMessage: TBytes;
  lBuffers: array [0 .. 3] of TSecBuffer;
  lDesc: TSecBufferDesc;
  lStatus: Integer;
begin
  lSource := @ABuffer;
  lLeft := ACount;
  while lLeft > 0 do
  begin
    lCount := Min(lLeft, Integer(FSizes.MaxMessage));
    SetLength(lMessage, Integer(FSizes.Header + FSizes.Trailer) + lCount);
    Move(lSource^, lMessage[FSizes.Header], lCount);
    lBuffers[0] := SecBuffer(cBufferHeader, @lMessage[0], FSizes.Header);
    lBuffers[1] := SecBuffer(cBufferData, @lMessage[FSizes.Header], lCount);
    lBuffers[2] := SecBuffer(cBufferTrailer, PByte(@lMessage[0]) + Integer(FSizes.Header) + lCount, FSizes.Trailer);
    lBuffers[3] := SecBuffer(cBufferEmpty, nil, 0);
    lDesc.Version := 0;
    lDesc.Count := Length(lBuffers);
    lDesc.Buffers := @lBuffers[0];
    lStatus := EncryptMessage(FContext, 0, lDesc, 0);
    if lStatus <> cStatusOk then
    begin
      Fail(lStatus);
    end;
    FOwner.RawWrite(lMessage[0], lBuffers[0].Size + lBuffers[1].Size + lBuffers[2].Size);
    Inc(lSource, lCount);
    Dec(lLeft, lCount);
  end;
end;
{$ENDIF}

{$IFDEF POSIX}
{ TOpenSslLayer }

type
  TPollFd = record
    Fd: Integer;
    Events: SmallInt;
    Happened: SmallInt;
  end;

  // The functions of OpenSSL that are needed; nil until the library is loaded.
  TOpenSsl = class
  private
    class var
      FLock: TCriticalSection;
      FContext: array [Boolean] of Pointer;
    class procedure Load; static;
    class function NewContext(const AIsChecked: Boolean): Pointer; static;
  public
    class var
      ClientMethod: function: Pointer; cdecl;
      ContextNew: function(AMethod: Pointer): Pointer; cdecl;
      ContextControl: function(AContext: Pointer; ACommand: Integer; AValue: NativeInt; AData: Pointer): NativeInt;
        cdecl;
      SetDefaultPaths: function(AContext: Pointer): Integer; cdecl;
      SetVerify: procedure(AContext: Pointer; AMode: Integer; ACallback: Pointer); cdecl;
      New: function(AContext: Pointer): Pointer; cdecl;
      Free: procedure(ASsl: Pointer); cdecl;
      Control: function(ASsl: Pointer; ACommand: Integer; AValue: NativeInt; AData: Pointer): NativeInt; cdecl;
      SetFd: function(ASsl: Pointer; AFd: Integer): Integer; cdecl;
      SetHost: function(ASsl: Pointer; AName: MarshaledAString): Integer; cdecl;
      GetParam: function(ASsl: Pointer): Pointer; cdecl;
      SetIp: function(AParam: Pointer; AAddress: MarshaledAString): Integer; cdecl;
      Connect: function(ASsl: Pointer): Integer; cdecl;
      Read: function(ASsl: Pointer; ABuffer: Pointer; ACount: Integer): Integer; cdecl;
      Write: function(ASsl: Pointer; ABuffer: Pointer; ACount: Integer): Integer; cdecl;
      GetError: function(ASsl: Pointer; AResult: Integer): Integer; cdecl;
      VerifyResult: function(ASsl: Pointer): NativeInt; cdecl;
      VerifyText: function(ACode: NativeInt): MarshaledAString; cdecl;
      LastError: function: NativeUInt; cdecl;
      ClearErrors: procedure; cdecl;
      ReasonText: function(ACode: NativeUInt): MarshaledAString; cdecl;
    class constructor Create;
    class destructor Destroy;
    // The context of all connections of one kind; False when OpenSSL is missing.
    class function TryGetContext(const AIsChecked: Boolean; out AContext: Pointer): Boolean; static;
  end;

  TOpenSslLayer = class(TSecureLayer)
  private
    FOwner: TNetConnection;
    FSsl: Pointer;
    procedure SetName;
    // Raises, or returns when the other side closed the connection.
    procedure Check(const AResult: Integer);
    procedure FailSecure(const AReason: string);
  public
    constructor Create(const AOwner: TNetConnection);
    destructor Destroy; override;
    function Read(var ABuffer; const ACount: Integer): Integer; override;
    procedure Write(const ABuffer; const ACount: Integer); override;
  end;

function poll(var VFds: TPollFd; ACount: NativeUInt; ATimeoutMs: Integer): Integer; cdecl;
  external libc name _PU + 'poll';

class constructor TOpenSsl.Create;
begin
  FLock := TCriticalSection.Create;
end;

class destructor TOpenSsl.Destroy;
begin
  // The library and its contexts stay until the process ends: a connection may still use them.
  FreeAndNil(FLock);
end;

class procedure TOpenSsl.Load;
const
  cNames: array [0 .. 2] of MarshaledAString = ('libssl.so.3', 'libssl.so.1.1', 'libssl.so');
var
  lLibrary: NativeUInt;
  lName: MarshaledAString;

  // Also finds the functions of libcrypto, because libssl depends on it.
  function Find(const AName: MarshaledAString): Pointer;
  begin
    Result := dlsym(lLibrary, AName);
  end;

begin
  lLibrary := 0;
  for lName in cNames do
  begin
    lLibrary := dlopen(lName, RTLD_NOW);
    if lLibrary <> 0 then
      break;
  end;
  if lLibrary = 0 then
    exit;
  @ContextNew := Find('SSL_CTX_new');
  @ContextControl := Find('SSL_CTX_ctrl');
  @SetDefaultPaths := Find('SSL_CTX_set_default_verify_paths');
  @SetVerify := Find('SSL_CTX_set_verify');
  @New := Find('SSL_new');
  @Free := Find('SSL_free');
  @Control := Find('SSL_ctrl');
  @SetFd := Find('SSL_set_fd');
  @SetHost := Find('SSL_set1_host');
  @GetParam := Find('SSL_get0_param');
  @SetIp := Find('X509_VERIFY_PARAM_set1_ip_asc');
  @Connect := Find('SSL_connect');
  @Read := Find('SSL_read');
  @Write := Find('SSL_write');
  @GetError := Find('SSL_get_error');
  @VerifyResult := Find('SSL_get_verify_result');
  @VerifyText := Find('X509_verify_cert_error_string');
  @LastError := Find('ERR_get_error');
  @ClearErrors := Find('ERR_clear_error');
  @ReasonText := Find('ERR_reason_error_string');
  // Last: this one says that everything is there.
  if Assigned(SetHost) and Assigned(SetIp) and Assigned(ReasonText) then
  begin
    @ClientMethod := Find('TLS_client_method');
  end;
  // OpenSSL writes to the socket itself; without this a broken connection ends the whole process.
  signal(SIGPIPE, TSignalHandler(SIG_IGN));
end;

class function TOpenSsl.NewContext(const AIsChecked: Boolean): Pointer;
const
  cSetMinProtocol = 123;
  cTls12 = $0303;
begin
  Result := ContextNew(ClientMethod());
  if Result = nil then
    exit;
  ContextControl(Result, cSetMinProtocol, cTls12, nil);
  SetDefaultPaths(Result);
  SetVerify(Result, Ord(AIsChecked), nil);
end;

class function TOpenSsl.TryGetContext(const AIsChecked: Boolean; out AContext: Pointer): Boolean;
begin
  FLock.Enter;
  try
    if not Assigned(ClientMethod) then
    begin
      Load;
    end;
    if Assigned(ClientMethod) and (FContext[AIsChecked] = nil) then
    begin
      FContext[AIsChecked] := NewContext(AIsChecked);
    end;
    AContext := FContext[AIsChecked];
    Result := AContext <> nil;
  finally
    FLock.Leave;
  end;
end;

constructor TOpenSslLayer.Create(const AOwner: TNetConnection);
var
  lContext: Pointer;
  lResult: Integer;
begin
  inherited Create;
  FOwner := AOwner;
  if not TOpenSsl.TryGetContext(not AOwner.FOptions.IsCertificateIgnored, lContext) then
  begin
    FailSecure(_(rsNoOpenSsl));
  end;
  FSsl := TOpenSsl.New(lContext);
  SetName;
  TOpenSsl.SetFd(FSsl, AOwner.FSocket);
  TOpenSsl.ClearErrors();
  lResult := TOpenSsl.Connect(FSsl);
  if lResult <> 1 then
  begin
    Check(lResult);
    FailSecure(_(rsClosed));
  end;
end;

destructor TOpenSslLayer.Destroy;
begin
  if FSsl <> nil then
  begin
    TOpenSsl.Free(FSsl);
  end;
  inherited;
end;

procedure TOpenSslLayer.SetName;
const
  cSetHostName = 55;
var
  lName: UTF8String;
begin
  lName := UTF8String(FOwner.FOptions.Host);
  // An address is no name: it goes into another part of the certificate, and not into the greeting.
  if TOpenSsl.SetIp(TOpenSsl.GetParam(FSsl), MarshaledAString(lName)) = 1 then
    exit;
  TOpenSsl.Control(FSsl, cSetHostName, 0, MarshaledAString(lName));
  if TOpenSsl.SetHost(FSsl, MarshaledAString(lName)) <> 1 then
  begin
    FailSecure(FOwner.FOptions.Host);
  end;
end;

procedure TOpenSslLayer.FailSecure(const AReason: string);
begin
  raise EConnectionError.Create(TConnectionFailure.Secure, Format(_(rsSecureFailed), [FOwner.FOptions.Host, AReason]));
end;

procedure TOpenSslLayer.Check(const AResult: Integer);
const
  cErrorSsl = 1;
  cErrorWantRead = 2;
  cErrorWantWrite = 3;
  cErrorSystem = 5;
  cErrorClosed = 6;
var
  lErrno: Integer;
  lVerify: NativeInt;
begin
  lErrno := errno;
  case TOpenSsl.GetError(FSsl, AResult) of
    cErrorClosed:
      exit;
    cErrorWantRead, cErrorWantWrite:
      // The socket itself waits, so this is its time limit.
      FOwner.RaiseLast(EAGAIN);
    cErrorSystem:
      FOwner.RaiseLast(lErrno);
    cErrorSsl:
      begin
        lVerify := TOpenSsl.VerifyResult(FSsl);
        if (lVerify <> 0) and not FOwner.FOptions.IsCertificateIgnored then
          raise EConnectionError.Create(TConnectionFailure.Certificate, Format(_(rsBadCertificate),
            [FOwner.FOptions.Host, string(UTF8String(TOpenSsl.VerifyText(lVerify)))]));
        FailSecure(string(UTF8String(TOpenSsl.ReasonText(TOpenSsl.LastError()))));
      end;
  else
    FailSecure(IntToStr(AResult));
  end;
end;

function TOpenSslLayer.Read(var ABuffer; const ACount: Integer): Integer;
begin
  TOpenSsl.ClearErrors();
  Result := TOpenSsl.Read(FSsl, @ABuffer, ACount);
  if Result <= 0 then
  begin
    Check(Result);
    Result := 0;
  end;
end;

procedure TOpenSslLayer.Write(const ABuffer; const ACount: Integer);
var
  lResult: Integer;
begin
  if ACount = 0 then
    exit;
  TOpenSsl.ClearErrors();
  // Without partial writes, one call sends everything.
  lResult := TOpenSsl.Write(FSsl, @ABuffer, ACount);
  if lResult <= 0 then
  begin
    Check(lResult);
    FOwner.RaiseLast(EPIPE);
  end;
end;
{$ENDIF}

{ TNetConnection }

constructor TNetConnection.Create(const AOptions: TConnectionOptions);
{$IFDEF MSWINDOWS}
const
  cWinsockVersion = $0202;
var
  lData: TWSAData;
{$ENDIF}
begin
  inherited Create;
  FOptions := AOptions;
  FSocket := cNoSocket;
  {$IFDEF MSWINDOWS}
  WSAStartup(cWinsockVersion, lData);
  {$ENDIF}
  Connect;
  SetTimeouts;
  if FOptions.IsSecure then
  begin
    {$IFDEF MSWINDOWS}
    FSecure := TSChannelLayer.Create(Self);
    {$ELSE}
    FSecure := TOpenSslLayer.Create(Self);
    {$ENDIF}
  end;
end;

destructor TNetConnection.Destroy;
begin
  FreeAndNil(FSecure);
  CloseSocket;
  {$IFDEF MSWINDOWS}
  WSACleanup;
  {$ENDIF}
  inherited;
end;

procedure TNetConnection.CloseSocket;
begin
  if FSocket = cNoSocket then
    exit;
  {$IFDEF MSWINDOWS}
  Winapi.Winsock2.closesocket(TSocket(FSocket));
  {$ELSE}
  __close(FSocket);
  {$ENDIF}
  FSocket := cNoSocket;
end;

{$IFDEF MSWINDOWS}
// Connects within the time; False when it did not work. The socket waits again afterwards.
function TryConnect(const ASocket: NativeInt; const AAddress: PAddrInfo; const ATimeoutMs: Integer): Boolean;
var
  lNonBlocking: Cardinal;
  lWritable: TFDSet;
  lFailed: TFDSet;
  lTime: TTimeVal;
begin
  lNonBlocking := 1;
  ioctlsocket(TSocket(ASocket), Integer(FIONBIO), lNonBlocking);
  Result := Winapi.Winsock2.connect(TSocket(ASocket), AAddress.ai_addr^, Integer(AAddress.ai_addrlen)) = 0;
  if not Result and (WSAGetLastError = WSAEWOULDBLOCK) then
  begin
    FD_ZERO(lWritable);
    _FD_SET(TSocket(ASocket), lWritable);
    lFailed := lWritable;
    lTime.tv_sec := ATimeoutMs div cMsPerSec;
    lTime.tv_usec := (ATimeoutMs mod cMsPerSec) * cMsPerSec;
    Result := (select(0, nil, @lWritable, @lFailed, @lTime) > 0) and FD_ISSET(TSocket(ASocket), lWritable);
  end;
  lNonBlocking := 0;
  ioctlsocket(TSocket(ASocket), Integer(FIONBIO), lNonBlocking);
end;
{$ELSE}
function TryConnect(const ASocket: NativeInt; const AAddress: PAddrInfo; const ATimeoutMs: Integer): Boolean;
const
  cWritable = 4; // POLLOUT
var
  lFlags: Integer;
  lPoll: TPollFd;
  lError: Integer;
  lSize: socklen_t;
begin
  lFlags := fcntl(ASocket, F_GETFL, 0);
  fcntl(ASocket, F_SETFL, lFlags or O_NONBLOCK);
  Result := Posix.SysSocket.connect(ASocket, AAddress.ai_addr^, AAddress.ai_addrlen) = 0;
  if not Result and (errno = EINPROGRESS) then
  begin
    lPoll.Fd := ASocket;
    lPoll.Events := cWritable;
    lPoll.Happened := 0;
    if poll(lPoll, 1, ATimeoutMs) > 0 then
    begin
      lError := 0;
      lSize := SizeOf(lError);
      Result := (getsockopt(ASocket, SOL_SOCKET, SO_ERROR, lError, lSize) = 0) and (lError = 0);
    end;
  end;
  fcntl(ASocket, F_SETFL, lFlags);
end;
{$ENDIF}

procedure TNetConnection.Connect;
var
  lHints: addrinfo;
  lFirst: PAddrInfo;
  lAddress: PAddrInfo;
  lHost: UTF8String;
  lPort: UTF8String;
  lUntilMs: UInt64;
  lLeftMs: Int64;
begin
  lHints := Default(addrinfo);
  lHints.ai_family := AF_UNSPEC;
  lHints.ai_socktype := SOCK_STREAM;
  lHost := UTF8String(FOptions.Host);
  lPort := UTF8String(IntToStr(FOptions.Port));
  lFirst := nil;
  if (FOptions.Host = '') or
    (getaddrinfo(MarshaledAString(lHost), MarshaledAString(lPort), lHints, lFirst) <> 0) or (lFirst = nil) then
    raise EConnectionError.Create(TConnectionFailure.NotFound, Format(_(rsNotFound), [FOptions.Host]));
  try
    lUntilMs := MonotonicMs + UInt64(FOptions.ConnectTimeoutMs);
    lLeftMs := FOptions.ConnectTimeoutMs;
    lAddress := lFirst;
    while (lAddress <> nil) and (lLeftMs > 0) do
    begin
      FSocket := NativeInt(socket(lAddress.ai_family, lAddress.ai_socktype, lAddress.ai_protocol));
      if (FSocket <> cNoSocket) and TryConnect(FSocket, lAddress, Integer(lLeftMs)) then
        exit;
      CloseSocket;
      lAddress := lAddress.ai_next;
      lLeftMs := Int64(lUntilMs) - Int64(MonotonicMs);
    end;
  finally
    freeaddrinfo(lFirst^);
  end;
  if lLeftMs <= 0 then
    raise EConnectionError.Create(TConnectionFailure.TimedOut, Format(_(rsTimedOut),
      [FOptions.Host, FOptions.ConnectTimeoutMs div cMsPerSec]));
  raise EConnectionError.Create(TConnectionFailure.Refused, Format(_(rsRefused), [FOptions.Host, FOptions.Port]));
end;

procedure TNetConnection.SetTimeouts;
{$IFDEF MSWINDOWS}
var
  lTime: Integer;
begin
  lTime := FOptions.IdleTimeoutMs;
  setsockopt(TSocket(FSocket), SOL_SOCKET, SO_RCVTIMEO, MarshaledAString(@lTime), SizeOf(lTime));
  setsockopt(TSocket(FSocket), SOL_SOCKET, SO_SNDTIMEO, MarshaledAString(@lTime), SizeOf(lTime));
end;
{$ELSE}
var
  lTime: timeval;
begin
  lTime.tv_sec := FOptions.IdleTimeoutMs div cMsPerSec;
  lTime.tv_usec := (FOptions.IdleTimeoutMs mod cMsPerSec) * cMsPerSec;
  setsockopt(FSocket, SOL_SOCKET, SO_RCVTIMEO, lTime, SizeOf(lTime));
  setsockopt(FSocket, SOL_SOCKET, SO_SNDTIMEO, lTime, SizeOf(lTime));
end;
{$ENDIF}

procedure TNetConnection.RaiseLast(const ACode: Integer);
var
  lIsTimeout: Boolean;
begin
  {$IFDEF MSWINDOWS}
  lIsTimeout := ACode = WSAETIMEDOUT;
  {$ELSE}
  lIsTimeout := (ACode = EAGAIN) or (ACode = ETIMEDOUT);
  {$ENDIF}
  if lIsTimeout and not FIsAborted then
    raise EConnectionError.Create(TConnectionFailure.TimedOut, Format(_(rsTimedOut),
      [FOptions.Host, FOptions.IdleTimeoutMs div cMsPerSec]));
  raise EConnectionError.Create(TConnectionFailure.Closed, Format(_(rsClosed), [FOptions.Host]));
end;

function TNetConnection.RawRead(var ABuffer; const ACount: Integer): Integer;
begin
  {$IFDEF MSWINDOWS}
  Result := recv(TSocket(FSocket), ABuffer, ACount, 0);
  if Result < 0 then
  begin
    RaiseLast(WSAGetLastError);
  end;
  {$ELSE}
  repeat
    Result := recv(FSocket, ABuffer, ACount, 0);
  until (Result >= 0) or (errno <> EINTR);
  if Result < 0 then
  begin
    RaiseLast(errno);
  end;
  {$ENDIF}
end;

procedure TNetConnection.RawWrite(const ABuffer; const ACount: Integer);
var
  lData: PByte;
  lLeft: Integer;
  lSent: Integer;
begin
  lData := @ABuffer;
  lLeft := ACount;
  while lLeft > 0 do
  begin
    {$IFDEF MSWINDOWS}
    lSent := send(TSocket(FSocket), lData^, lLeft, 0);
    if lSent < 0 then
    begin
      RaiseLast(WSAGetLastError);
    end;
    {$ELSE}
    lSent := send(FSocket, lData^, lLeft, MSG_NOSIGNAL);
    if (lSent < 0) and (errno = EINTR) then
      continue;
    if lSent < 0 then
    begin
      RaiseLast(errno);
    end;
    {$ENDIF}
    Inc(lData, lSent);
    Dec(lLeft, lSent);
  end;
end;

function TNetConnection.Read(var ABuffer; const ACount: Integer): Integer;
begin
  if FSecure <> nil then
  begin
    Result := FSecure.Read(ABuffer, ACount);
  end
  else
  begin
    Result := RawRead(ABuffer, ACount);
  end;
  if (Result = 0) and FIsAborted then
    raise EConnectionError.Create(TConnectionFailure.Closed, Format(_(rsClosed), [FOptions.Host]));
end;

procedure TNetConnection.Write(const ABytes: TBytes);
begin
  if Length(ABytes) = 0 then
    exit;
  if FSecure <> nil then
  begin
    FSecure.Write(ABytes[0], Length(ABytes));
  end
  else
  begin
    RawWrite(ABytes[0], Length(ABytes));
  end;
end;

procedure TNetConnection.Abort;
const
  cBoth = 2;
begin
  FIsAborted := True;
  {$IFDEF MSWINDOWS}
  shutdown(TSocket(FSocket), cBoth);
  {$ELSE}
  shutdown(FSocket, cBoth);
  {$ENDIF}
end;

end.
