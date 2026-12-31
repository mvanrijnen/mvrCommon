unit mvr.Core.Http;

{ A small HTTP client for calling web APIs: GET and POST with a total time limit, a size limit and safe redirects.
  Cross-platform (System.Net.HttpClient: WinHTTP on Windows, libcurl on Linux, so the OS does the TLS).

  Origin: written for AllArr; IPTVGateway (IPTV.Source.Http), CoinTrader (Bitvavo) and PostcodeX each have their own
  THTTPClient wrapper.

  - The time limit covers the whole call. ResponseTimeout of THTTPClient restarts with every block that comes in, so a
    slow server could keep a thread busy forever.
  - THTTPClient sends all headers again after a redirect, also to another host. Here the added headers (an API key)
    go only to the host and scheme they were meant for, and https never falls back to http.
  - A redirect of a POST is not followed but given back as the answer: the body stays with the address it was meant for.
  - Messages of EWebError name the host, never the URL: the query often contains a key.
  - One TWebClient may be used from several threads once its properties and headers are set.
  - Not for servers that send broken HTTP: WinHTTP refuses those (see IPTV.Source.Http). }

interface

uses
  System.Generics.Collections,
  System.SysUtils;

type
  {$SCOPEDENUMS ON}
  /// <summary>Why a call gave no answer.</summary>
  TWebFailure = (BadUrl, NoConnection, Timeout, TooLarge, BadRedirect);
  {$SCOPEDENUMS OFF}

  /// <summary>There is no usable answer. An HTTP status such as 404 is an answer and raises nothing.</summary>
  EWebError = class(Exception)
  private
    FFailure: TWebFailure;
    FHost: string;
    FDetail: string;
    FLocation: string;
  public
    constructor Create(const AFailure: TWebFailure; const AMessage: string; const AHost: string = '';
      const ADetail: string = ''; const ALocation: string = '');
    property Failure: TWebFailure read FFailure;
    /// <summary>The host that was called, for a message of your own; '' for BadUrl.</summary>
    property Host: string read FHost;
    /// <summary>What the system said about a failed connection.</summary>
    property Detail: string read FDetail;
    /// <summary>With BadRedirect: where the server pointed to, for example a magnet link. It can contain a key, so it is
    /// not in the message.</summary>
    property Location: string read FLocation;
  end;

  /// <summary>The answer of a server.</summary>
  TWebAnswer = record
    StatusCode: Integer;
    /// <summary>In lower case and without parameters, e.g. 'application/json'.</summary>
    ContentType: string;
    Body: TBytes;
    /// <summary>The seconds of a Retry-After header; 0 without one.</summary>
    RetryAfterSec: Integer;
    /// <summary>The cookies this answer sets, in the form of a Cookie header ('a=1; b=2'). TWebClient keeps none: send
    /// them back with AddHeader('Cookie', ...).</summary>
    Cookies: string;
    /// <summary>Is the status 2xx?</summary>
    function IsOk: Boolean;
    /// <summary>The body as text: UTF-8 (with or without BOM), or Latin-1 when it is not valid UTF-8.</summary>
    function Text: string;
  end;

  /// <summary>Calls web APIs.</summary>
  TWebClient = class
  public
    const
      cDefaultTimeoutMs = 15000;
      cDefaultMaxBytes = 16 * 1024 * 1024;
      cMaxRedirects = 5;
  private
    FHeaders: TList<TPair<string, string>>;
    FUserAgent: string;
    FTimeoutMs: Integer;
    FMaxBytes: Int64;
    function SendOnce(const AMethod, AUrl: string; const AWithHeaders: Boolean; const ADeadlineMs: Int64;
      const ABody: TBytes; const AContentType: string; out ALocation: string): TWebAnswer;
    function TimeoutText(const AHost: string): string;
  public
    /// <summary>AUserAgent identifies the program, e.g. 'AllArr/1.0'.</summary>
    constructor Create(const AUserAgent: string);
    destructor Destroy; override;
    /// <summary>Sends this header with every call, but not to another host after a redirect.</summary>
    procedure AddHeader(const AName, AValue: string);
    /// <summary>Gets AUrl (http or https). EWebError without an answer.</summary>
    function Get(const AUrl: string): TWebAnswer;
    /// <summary>Sends ABody to AUrl, e.g. as 'application/json'. EWebError without an answer.</summary>
    function Post(const AUrl: string; const ABody: TBytes; const AContentType: string): TWebAnswer;
    /// <summary>Any other method, e.g. PUT or DELETE. Without AContentType there is no body. Does not follow a redirect.
    /// EWebError without an answer.</summary>
    function Send(const AMethod, AUrl: string; const ABody: TBytes = nil; const AContentType: string = ''): TWebAnswer;
    /// <summary>AText percent-encoded for a path segment or a query value.</summary>
    class function Encode(const AText: string): string; static;
    /// <summary>AUrl with AName=AValue added to its query.</summary>
    class function AddQuery(const AUrl, AName, AValue: string): string; static;
    /// <summary>Time limit for the whole call, redirects included.</summary>
    property TimeoutMs: Integer read FTimeoutMs write FTimeoutMs;
    /// <summary>A larger body is refused.</summary>
    property MaxBytes: Int64 read FMaxBytes write FMaxBytes;
  end;

implementation

uses
  System.Classes,
  System.Math,
  System.Net.HttpClient,
  System.Net.URLClient,
  mvr.Core.Lang,
  mvr.Core.Time;

const
  scHttp = 'http';
  scHttps = 'https';
  scHeaderLocation = 'Location';
  scHeaderRetryAfter = 'Retry-After';
  cStatusOkMin = 200;
  cStatusOkMax = 299;
  cCodePageLatin1 = 28591;
  cUnreserved = ['A' .. 'Z', 'a' .. 'z', '0' .. '9', '-', '.', '_', '~'];

resourcestring
  rsBadUrl = 'Het adres is geen geldig http- of https-adres';
  rsNoConnection = 'Geen verbinding met %s: %s';
  rsTimeout = '%s antwoordde niet binnen %d seconden';
  rsTooLarge = 'Het antwoord van %s is te groot';
  rsBadRedirect = '%s verwijst door naar een adres dat niet mag';
  rsTooManyRedirects = '%s verwijst te vaak door';

function ParseUrl(const AUrl: string): TURI;
begin
  try
    Result := TURI.Create(AUrl);
  except
    on E: ENetURIException do
      raise EWebError.Create(TWebFailure.BadUrl, _(rsBadUrl));
  end;
  if (Result.Host = '') or not (SameText(Result.Scheme, scHttp) or SameText(Result.Scheme, scHttps)) then
    raise EWebError.Create(TWebFailure.BadUrl, _(rsBadUrl));
end;

// Does the location of a redirect start with a scheme that is not a web address, such as 'magnet:?xt=...'? TURI takes that
// for a relative path.
function HasOtherScheme(const ALocation: string): Boolean;
var
  lEnd: Integer;
begin
  lEnd := ALocation.IndexOfAny([':', '/', '?', '#']);
  Result := (lEnd > 0) and (ALocation.Chars[lEnd] = ':') and not ALocation.StartsWith('http:', True) and
    not ALocation.StartsWith('https:', True);
end;

function IsRedirect(const AStatusCode: Integer): Boolean;
begin
  case AStatusCode of
    301, 302, 303, 307, 308:
      Result := True;
  else
    Result := False;
  end;
end;

{ EWebError }

constructor EWebError.Create(const AFailure: TWebFailure; const AMessage, AHost, ADetail, ALocation: string);
begin
  inherited Create(AMessage);
  FFailure := AFailure;
  FHost := AHost;
  FDetail := ADetail;
  FLocation := ALocation;
end;

{ TWebAnswer }

function TWebAnswer.IsOk: Boolean;
begin
  Result := (StatusCode >= cStatusOkMin) and (StatusCode <= cStatusOkMax);
end;

function TWebAnswer.Text: string;
var
  lStart: Integer;
  lEncoding: TEncoding;
begin
  lStart := 0;
  if (Length(Body) >= 3) and (Body[0] = $EF) and (Body[1] = $BB) and (Body[2] = $BF) then
  begin
    lStart := 3;
  end;
  try
    Result := TEncoding.UTF8.GetString(Body, lStart, Length(Body) - lStart);
  except
    on E: EEncodingError do
    begin
      // The RTL raises on invalid UTF-8 instead of replacing it.
      lEncoding := TEncoding.GetEncoding(cCodePageLatin1);
      try
        Result := lEncoding.GetString(Body);
      finally
        FreeAndNil(lEncoding);
      end;
    end;
  end;
end;

{ TWebClient }

constructor TWebClient.Create(const AUserAgent: string);
begin
  inherited Create;
  FHeaders := TList<TPair<string, string>>.Create;
  FUserAgent := AUserAgent;
  FTimeoutMs := cDefaultTimeoutMs;
  FMaxBytes := cDefaultMaxBytes;
end;

destructor TWebClient.Destroy;
begin
  FreeAndNil(FHeaders);
  inherited;
end;

procedure TWebClient.AddHeader(const AName, AValue: string);
begin
  FHeaders.Add(TPair<string, string>.Create(AName, AValue));
end;

class function TWebClient.Encode(const AText: string): string;
var
  lByte: Byte;
begin
  Result := '';
  for lByte in TEncoding.UTF8.GetBytes(AText) do
  begin
    if AnsiChar(lByte) in cUnreserved then
    begin
      Result := Result + Char(lByte);
    end
    else
    begin
      Result := Result + '%' + IntToHex(lByte, 2);
    end;
  end;
end;

class function TWebClient.AddQuery(const AUrl, AName, AValue: string): string;
begin
  if AUrl.Contains('?') then
  begin
    Result := AUrl + '&';
  end
  else
  begin
    Result := AUrl + '?';
  end;
  Result := Result + Encode(AName) + '=' + Encode(AValue);
end;

function TWebClient.TimeoutText(const AHost: string): string;
begin
  Result := Format(_(rsTimeout), [AHost, Ceil(FTimeoutMs / MSecsPerSec)]);
end;

function TWebClient.SendOnce(const AMethod, AUrl: string; const AWithHeaders: Boolean; const ADeadlineMs: Int64;
  const ABody: TBytes; const AContentType: string; out ALocation: string): TWebAnswer;
var
  lClient: THTTPClient;
  lStream: TBytesStream;
  lBody: TBytesStream;
  lResponse: IHTTPResponse;
  lHeaders: TNetHeaders;
  lHeader: TPair<string, string>;
  lHost: string;
  lDetail: string;
  lRemainingMs: Integer;
  lIsLate: Boolean;
  lCookie: TCookie;
  lIsTooLarge: Boolean;
  lMaxBytes: Int64;
begin
  Result := Default(TWebAnswer);
  ALocation := '';
  lHost := ParseUrl(AUrl).Host;
  lRemainingMs := Integer(ADeadlineMs - Int64(MonotonicMs));
  if lRemainingMs <= 0 then
    raise EWebError.Create(TWebFailure.Timeout, TimeoutText(lHost), lHost);
  lHeaders := [];
  if AWithHeaders then
  begin
    for lHeader in FHeaders do
    begin
      lHeaders := lHeaders + [TNetHeader.Create(lHeader.Key, lHeader.Value)];
    end;
  end;
  lIsLate := False;
  lIsTooLarge := False;
  lMaxBytes := FMaxBytes;
  lStream := nil;
  lBody := nil;
  lClient := THTTPClient.Create;
  try
    lStream := TBytesStream.Create;
    lClient.UserAgent := FUserAgent;
    lClient.HandleRedirects := False;
    lClient.AllowCookies := False;
    lClient.ConnectionTimeout := lRemainingMs;
    lClient.SendTimeout := lRemainingMs;
    lClient.ResponseTimeout := lRemainingMs;
    lClient.ReceiveDataCallBack :=
      procedure(const ASender: TObject; AContentLength, AReadCount: Int64; var AAbort: Boolean)
      begin
        lIsTooLarge := lIsTooLarge or (AReadCount > lMaxBytes) or (AContentLength > lMaxBytes);
        lIsLate := lIsLate or (Int64(MonotonicMs) > ADeadlineMs);
        AAbort := lIsTooLarge or lIsLate;
      end;
    try
      if AContentType <> '' then
      begin
        lBody := TBytesStream.Create(ABody);
        lHeaders := lHeaders + [TNetHeader.Create('Content-Type', AContentType)];
      end;
      lResponse := lClient.Execute(AMethod, TURI.Create(AUrl), lBody, lStream, lHeaders) as IHTTPResponse;
    except
      on E: Exception do
      begin
        // An abort from the callback can surface as an exception too.
        if not lIsTooLarge then
        begin
          if lIsLate or (Int64(MonotonicMs) >= ADeadlineMs) then
            raise EWebError.Create(TWebFailure.Timeout, TimeoutText(lHost), lHost);
          lDetail := E.Message.Replace(AUrl, lHost);
          raise EWebError.Create(TWebFailure.NoConnection, Format(_(rsNoConnection), [lHost, lDetail]), lHost, lDetail);
        end;
      end;
    end;
    if lIsTooLarge or (lStream.Size > lMaxBytes) then
      raise EWebError.Create(TWebFailure.TooLarge, Format(_(rsTooLarge), [lHost]), lHost);
    if lIsLate then
      raise EWebError.Create(TWebFailure.Timeout, TimeoutText(lHost), lHost);
    Result.StatusCode := lResponse.StatusCode;
    Result.ContentType := (lResponse.MimeType + ';').Split([';'])[0].Trim.ToLower;
    Result.RetryAfterSec := Max(StrToIntDef(lResponse.HeaderValue[scHeaderRetryAfter], 0), 0);
    Result.Body := Copy(lStream.Bytes, 0, lStream.Size);
    Result.Cookies := '';
    for lCookie in lResponse.Cookies do
    begin
      if Result.Cookies <> '' then
      begin
        Result.Cookies := Result.Cookies + '; ';
      end;
      Result.Cookies := Result.Cookies + lCookie.Name + '=' + lCookie.Value;
    end;
    ALocation := lResponse.HeaderValue[scHeaderLocation];
  finally
    lResponse := nil;
    FreeAndNil(lClient);
    FreeAndNil(lBody);
    FreeAndNil(lStream);
  end;
end;

function TWebClient.Post(const AUrl: string; const ABody: TBytes; const AContentType: string): TWebAnswer;
const
  scAnyContent = 'application/octet-stream';
var
  lContentType: string;
  lLocation: string;
begin
  lContentType := AContentType;
  if lContentType = '' then
  begin
    lContentType := scAnyContent;
  end;
  Result := SendOnce(sHTTPMethodPost, AUrl, True, Int64(MonotonicMs) + FTimeoutMs, ABody, lContentType, lLocation);
end;

function TWebClient.Send(const AMethod, AUrl: string; const ABody: TBytes; const AContentType: string): TWebAnswer;
var
  lLocation: string;
begin
  Result := SendOnce(AMethod.ToUpper, AUrl, True, Int64(MonotonicMs) + FTimeoutMs, ABody, AContentType, lLocation);
end;

function TWebClient.Get(const AUrl: string): TWebAnswer;
var
  lStart: TURI;
  lCurrent: TURI;
  lNext: TURI;
  lUrl: string;
  lLocation: string;
  lDeadlineMs: Int64;
  lIsSameHost: Boolean;
  i: Integer;
begin
  lDeadlineMs := Int64(MonotonicMs) + FTimeoutMs;
  lUrl := AUrl;
  lStart := ParseUrl(lUrl);
  lCurrent := lStart;
  lIsSameHost := True;
  for i := 0 to cMaxRedirects do
  begin
    Result := SendOnce(sHTTPMethodGet, lUrl, lIsSameHost, lDeadlineMs, nil, '', lLocation);
    if not IsRedirect(Result.StatusCode) or (lLocation = '') then
      exit;
    if HasOtherScheme(lLocation) then
      raise EWebError.Create(TWebFailure.BadRedirect, Format(_(rsBadRedirect), [lCurrent.Host]), lCurrent.Host, '',
        lLocation);
    try
      lUrl := TURI.PathRelativeToAbs(lLocation, lCurrent);
      lNext := ParseUrl(lUrl);
    except
      on E: Exception do
        raise EWebError.Create(TWebFailure.BadRedirect, Format(_(rsBadRedirect), [lCurrent.Host]), lCurrent.Host, '',
          lLocation);
    end;
    if SameText(lCurrent.Scheme, scHttps) and not SameText(lNext.Scheme, scHttps) then
      raise EWebError.Create(TWebFailure.BadRedirect, Format(_(rsBadRedirect), [lCurrent.Host]), lCurrent.Host, '',
        lLocation);
    lIsSameHost := lIsSameHost and SameText(lNext.Host, lStart.Host) and (lNext.Port = lStart.Port) and
      SameText(lNext.Scheme, lStart.Scheme);
    lCurrent := lNext;
  end;
  raise EWebError.Create(TWebFailure.BadRedirect, Format(_(rsTooManyRedirects), [lStart.Host]), lStart.Host);
end;

end.
