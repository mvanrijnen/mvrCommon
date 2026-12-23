unit mvr.Win.Http;

{ Minimal HTTPS GET over WinHTTP: no third-party code, no OpenSSL, the system proxy, the system certificate store.
  Meant for small JSON answers (update checks, status calls), not for downloads of large files. Windows only.

  Origin: DesktopIconKeeper and RDCManagerX (the WinHTTP code of their update checks).

  - Only https (WINHTTP_FLAG_SECURE); redirects are off unless an allow-list callback is given, and never go from
    https to http. After redirects the final URL must pass the callback.
  - winhttp.dll is imported "delayed" (see mvr.Win.DllSearch); when it cannot be loaded Get returns False.
  - Proxy: automatic (Windows 8.1+, like the browser), falling back to the default proxy setting.
  - Answers above MaxBytes are refused. }

interface

type
  /// <summary>Decides whether a request may end at AUrl after redirects.</summary>
  TAllowUrlFunc = reference to function(const AUrl: string): Boolean;

  /// <summary>Result of a GET.</summary>
  THttpResult = record
    /// <summary>HTTP status code (0 when no answer came).</summary>
    Status: Integer;
    /// <summary>Body decoded as UTF-8.</summary>
    Body: string;
    /// <summary>Error text when the request failed ('' on success).</summary>
    Error: string;
    /// <summary>True when Status = 200 and the body was read completely.</summary>
    function IsOk: Boolean;
  end;

  /// <summary>One WinHTTP session; reuse it for several requests. Not thread-safe: one session per thread.</summary>
  THttpsClient = class
  private
    FSession: Pointer;
    FLoadError: string;
    FMaxBytes: Integer;
    FAccept: string;
  public
    const
      cDefaultMaxBytes = 1024 * 1024;
      cResolveTimeoutMs = 10000;
      cConnectTimeoutMs = 10000;
      cSendTimeoutMs = 10000;
      cReceiveTimeoutMs = 15000;
    /// <summary>Opens a session with AUserAgent (GitHub requires one).</summary>
    constructor Create(const AUserAgent: string);
    /// <summary>Closes the session.</summary>
    destructor Destroy; override;
    /// <summary>GET https://AHost/APath. AAllowRedirect: nil = no redirects; otherwise redirects are followed and
    /// the final URL must be allowed.</summary>
    function Get(const AHost, APath: string; const AAllowRedirect: TAllowUrlFunc = nil): THttpResult;
    /// <summary>Largest accepted answer in bytes.</summary>
    property MaxBytes: Integer read FMaxBytes write FMaxBytes;
    /// <summary>The Accept header value.</summary>
    property Accept: string read FAccept write FAccept;
  end;

implementation

uses
  Winapi.Windows,
  System.SysUtils,
  mvr.Core.Lang;

{$WARN SYMBOL_PLATFORM OFF}

type
  HINTERNET = Pointer;

const
  scWinHttp = 'winhttp.dll';
  cWinHttpAccessTypeAutomaticProxy = 4;
  cWinHttpAccessTypeDefaultProxy = 0;
  cWinHttpFlagSecure = $00800000;
  cWinHttpQueryStatusCode = 19;
  cWinHttpQueryFlagNumber = $20000000;
  cWinHttpOptionRedirectPolicy = 88;
  cWinHttpRedirectPolicyNever = 0;
  cWinHttpRedirectPolicyDisallowHttpsToHttp = 1;
  cWinHttpOptionUrl = 34;
  cHttpsPort = 443;
  cHttpOk = 200;
  cChunkSize = 8192;
  cMaxUrlChars = 2048;
  scGetVerb = 'GET';
  scAcceptFormat = 'Accept: %s';
  scDefaultAccept = 'application/vnd.github+json, application/json, application/octet-stream';
  scHttpStatus = 'HTTP %d';
  cWinHttpErrorFirst = 12000;
  cWinHttpErrorLast = 12999;
  scErrorFormat = '%s (%d)';
  scErrorCodeFormat = 'WinHTTP %d';

resourcestring
  rsUnknownRedirect = 'doorverwezen naar een onbekende server';
  rsAnswerTooLarge = 'antwoord te groot';

function WinHttpOpen(AAgent: PWideChar; AAccessType: DWORD; AProxy, AProxyBypass: PWideChar; AFlags: DWORD): HINTERNET; stdcall; external scWinHttp name 'WinHttpOpen' delayed;
function WinHttpConnect(ASession: HINTERNET; AServer: PWideChar; APort: Word; AReserved: DWORD): HINTERNET; stdcall; external scWinHttp name 'WinHttpConnect' delayed;
function WinHttpOpenRequest(AConnect: HINTERNET; AVerb, AObject, AVersion, AReferrer: PWideChar; AAcceptTypes: Pointer; AFlags: DWORD): HINTERNET; stdcall; external scWinHttp name 'WinHttpOpenRequest' delayed;
function WinHttpSetTimeouts(AHandle: HINTERNET; AResolve, AConnect, ASend, AReceive: Integer): BOOL; stdcall; external scWinHttp name 'WinHttpSetTimeouts' delayed;
function WinHttpSetOption(AHandle: HINTERNET; AOption: DWORD; ABuffer: Pointer; ALength: DWORD): BOOL; stdcall; external scWinHttp name 'WinHttpSetOption' delayed;
function WinHttpSendRequest(ARequest: HINTERNET; AHeaders: PWideChar; AHeadersLength: DWORD; AOptional: Pointer; AOptionalLength, ATotalLength: DWORD; AContext: NativeUInt): BOOL; stdcall; external scWinHttp name 'WinHttpSendRequest' delayed;
function WinHttpReceiveResponse(ARequest: HINTERNET; AReserved: Pointer): BOOL; stdcall; external scWinHttp name 'WinHttpReceiveResponse' delayed;
function WinHttpQueryHeaders(ARequest: HINTERNET; AInfoLevel: DWORD; AName: PWideChar; ABuffer: Pointer; var ABufferLength: DWORD; AIndex: PDWORD): BOOL; stdcall; external scWinHttp name 'WinHttpQueryHeaders' delayed;
function WinHttpReadData(ARequest: HINTERNET; ABuffer: Pointer; AToRead: DWORD; var ARead: DWORD): BOOL; stdcall; external scWinHttp name 'WinHttpReadData' delayed;
function WinHttpQueryOption(AHandle: HINTERNET; AOption: DWORD; ABuffer: Pointer; var ALength: DWORD): BOOL; stdcall; external scWinHttp name 'WinHttpQueryOption' delayed;
function WinHttpCloseHandle(AHandle: HINTERNET): BOOL; stdcall; external scWinHttp name 'WinHttpCloseHandle' delayed;

// The text of a Windows error, never empty: THttpResult.IsOk relies on that. The WinHTTP codes (12xxx) are not in the
// system's message table but in winhttp.dll.
function ErrorText(const ACode: Cardinal): string;
var
  lModule: HMODULE;
begin
  lModule := 0;
  if (ACode >= cWinHttpErrorFirst) and (ACode <= cWinHttpErrorLast) then
  begin
    lModule := GetModuleHandle(scWinHttp);
  end;
  Result := SysErrorMessage(ACode, lModule);
  if Result = '' then
  begin
    Result := Format(scErrorCodeFormat, [ACode]);
  end
  else
  begin
    Result := Format(scErrorFormat, [Result, ACode]);
  end;
end;

function THttpResult.IsOk: Boolean;
begin
  Result := (Status = cHttpOk) and (Error = '');
end;

constructor THttpsClient.Create(const AUserAgent: string);
begin
  inherited Create;
  FMaxBytes := cDefaultMaxBytes;
  FAccept := scDefaultAccept;
  try
    FSession := WinHttpOpen(PChar(AUserAgent), cWinHttpAccessTypeAutomaticProxy, nil, nil, 0);
    if FSession = nil then
    begin
      FSession := WinHttpOpen(PChar(AUserAgent), cWinHttpAccessTypeDefaultProxy, nil, nil, 0);
    end;
    if FSession = nil then
    begin
      FLoadError := ErrorText(GetLastError);
    end
    else
    begin
      WinHttpSetTimeouts(FSession, cResolveTimeoutMs, cConnectTimeoutMs, cSendTimeoutMs, cReceiveTimeoutMs);
    end;
  except
    on E: Exception do
    begin
      // winhttp.dll could not be loaded (delayed import): every Get reports this.
      FSession := nil;
      FLoadError := E.Message;
    end;
  end;
end;

destructor THttpsClient.Destroy;
begin
  if FSession <> nil then
  begin
    WinHttpCloseHandle(FSession);
  end;
  inherited Destroy;
end;

function THttpsClient.Get(const AHost, APath: string; const AAllowRedirect: TAllowUrlFunc): THttpResult;
var
  lAnswer: TBytes;
  lChunk: array[0..cChunkSize - 1] of Byte;
  lConnect: HINTERNET;
  lRequest: HINTERNET;
  lPolicy: DWORD;
  lRead: DWORD;
  lSize: DWORD;
  lStatus: DWORD;
  lUrl: array[0..cMaxUrlChars - 1] of Char;
begin
  Result := Default(THttpResult);
  if FSession = nil then
  begin
    Result.Error := FLoadError;
    exit;
  end;
  lRequest := nil;
  lConnect := WinHttpConnect(FSession, PChar(AHost), cHttpsPort, 0);
  try
    if lConnect <> nil then
    begin
      lRequest := WinHttpOpenRequest(lConnect, scGetVerb, PChar(APath), nil, nil, nil, cWinHttpFlagSecure);
    end;
    if lRequest = nil then
    begin
      Result.Error := ErrorText(GetLastError);
      exit;
    end;
    if Assigned(AAllowRedirect) then
    begin
      lPolicy := cWinHttpRedirectPolicyDisallowHttpsToHttp;
    end
    else
    begin
      lPolicy := cWinHttpRedirectPolicyNever;
    end;
    WinHttpSetOption(lRequest, cWinHttpOptionRedirectPolicy, @lPolicy, SizeOf(lPolicy));
    if not WinHttpSendRequest(lRequest, PChar(Format(scAcceptFormat, [FAccept])), DWORD(-1), nil, 0, 0, 0)
      or not WinHttpReceiveResponse(lRequest, nil) then
    begin
      Result.Error := ErrorText(GetLastError);
      exit;
    end;
    lSize := SizeOf(lStatus);
    lStatus := 0;
    WinHttpQueryHeaders(lRequest, cWinHttpQueryStatusCode or cWinHttpQueryFlagNumber, nil, @lStatus, lSize, nil);
    Result.Status := lStatus;
    if lStatus <> cHttpOk then
    begin
      Result.Error := Format(scHttpStatus, [lStatus]);
      exit;
    end;
    if Assigned(AAllowRedirect) then
    begin
      lSize := SizeOf(lUrl);
      FillChar(lUrl, SizeOf(lUrl), 0);
      if not WinHttpQueryOption(lRequest, cWinHttpOptionUrl, @lUrl[0], lSize) or not AAllowRedirect(string(lUrl)) then
      begin
        Result.Error := _(rsUnknownRedirect);
        exit;
      end;
    end;
    lAnswer := nil;
    repeat
      lRead := 0;
      if not WinHttpReadData(lRequest, @lChunk[0], SizeOf(lChunk), lRead) then
      begin
        Result.Error := ErrorText(GetLastError);
        exit;
      end;
      if lRead > 0 then
      begin
        SetLength(lAnswer, Length(lAnswer) + Integer(lRead));
        Move(lChunk[0], lAnswer[Length(lAnswer) - Integer(lRead)], lRead);
      end;
    until (lRead = 0) or (Length(lAnswer) > FMaxBytes);
    if Length(lAnswer) > FMaxBytes then
    begin
      Result.Error := _(rsAnswerTooLarge);
      exit;
    end;
    try
      Result.Body := TEncoding.UTF8.GetString(lAnswer);
    except
      on E: EEncodingError do
      begin
        Result.Error := E.Message;
      end;
    end;
  finally
    if lRequest <> nil then
    begin
      WinHttpCloseHandle(lRequest);
    end;
    if lConnect <> nil then
    begin
      WinHttpCloseHandle(lConnect);
    end;
  end;
end;

end.
