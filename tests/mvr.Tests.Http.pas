unit mvr.Tests.Http;

{ Tests of mvr.Core.Http against two local servers. }

interface

uses
  DUnitX.TestFramework,
  IdContext,
  IdCustomHTTPServer,
  IdHTTPServer,
  mvr.Core.Http;

type
  [TestFixture]
  THttpTests = class
  private
    FServer: TIdHTTPServer;
    FOther: TIdHTTPServer;
    FClient: TWebClient;
    function StartServer: TIdHTTPServer;
    procedure Answer(AContext: TIdContext; ARequest: TIdHTTPRequestInfo; AResponse: TIdHTTPResponseInfo);
    function Url(const APath: string): string;
    function OtherUrl(const APath: string): string;
    procedure ExpectFailure(const AUrl: string; const AFailure: TWebFailure);
  public
    [Setup]
    procedure SetUp;
    [TearDown]
    procedure TearDown;
    [Test]
    procedure ReadsTextAndHeaders;
    [Test]
    procedure StatusIsAnAnswer;
    [Test]
    procedure FollowsRedirects;
    [Test]
    procedure KeepsHeadersFromAnotherHost;
    [Test]
    procedure StopsARedirectLoop;
    [Test]
    procedure RefusesABadRedirect;
    [Test]
    procedure StopsATooLargeAnswer;
    [Test]
    procedure TimeLimitCoversASlowBody;
    [Test]
    procedure ErrorsDoNotShowTheUrl;
    [Test]
    procedure RefusesOtherSchemes;
    [Test]
    procedure EncodesQueries;
    [Test]
    procedure PostsABody;
    [Test]
    procedure DoesNotFollowARedirectOfAPost;
    [Test]
    procedure SendsAnyMethod;
    [Test]
    procedure ReadsCookiesButKeepsNone;
  end;

implementation

uses
  System.Classes,
  System.SysUtils,
  IdGlobal,
  IdSocketHandle,
  mvr.Core.Time;

const
  cSlowParts = 40;
  cSlowPartMs = 100;

function THttpTests.StartServer: TIdHTTPServer;
var
  lBinding: TIdSocketHandle;
begin
  Result := TIdHTTPServer.Create(nil);
  lBinding := Result.Bindings.Add;
  lBinding.IP := '127.0.0.1';
  lBinding.Port := 0;
  Result.OnCommandGet := Answer;
  Result.OnCommandOther := Answer;
  Result.Active := True;
end;

procedure THttpTests.SetUp;
begin
  FServer := StartServer;
  FOther := StartServer;
  FClient := TWebClient.Create('mvrTests/1.0');
  FClient.AddHeader('X-Key', 'hush');
end;

procedure THttpTests.TearDown;
begin
  FreeAndNil(FClient);
  FreeAndNil(FServer);
  FreeAndNil(FOther);
end;

function THttpTests.Url(const APath: string): string;
begin
  Result := Format('http://127.0.0.1:%d%s', [FServer.Bindings[0].Port, APath]);
end;

function THttpTests.OtherUrl(const APath: string): string;
begin
  Result := Format('http://127.0.0.1:%d%s', [FOther.Bindings[0].Port, APath]);
end;

procedure THttpTests.Answer(AContext: TIdContext; ARequest: TIdHTTPRequestInfo; AResponse: TIdHTTPResponseInfo);
var
  i: Integer;
begin
  AResponse.ContentType := 'text/plain; charset=utf-8';
  if ARequest.Document = '/echo' then
  begin
    AResponse.ContentText := Format('%s|%s|%s|caf'#$E9, [ARequest.RawHeaders.Values['X-Key'], ARequest.UserAgent,
      ARequest.QueryParams]);
  end
  else if ARequest.Document = '/post' then
  begin
    AResponse.ContentText := Format('%s|%s|%s|%d', [ARequest.Command, ARequest.RawHeaders.Values['X-Key'],
      ARequest.ContentType, ARequest.PostStream.Size]);
  end
  else if ARequest.Document = '/cookies' then
  begin
    AResponse.CustomHeaders.Add('Set-Cookie: SID=ab/c+d=; HttpOnly; path=/');
    AResponse.CustomHeaders.Add('Set-Cookie: other=2; path=/');
    AResponse.ContentText := '|' + ARequest.RawHeaders.Values['Cookie'];
  end
  else if ARequest.Document = '/busy' then
  begin
    AResponse.ResponseNo := 429;
    AResponse.CustomHeaders.Values['Retry-After'] := '7';
    AResponse.ContentText := 'slow down';
  end
  else if ARequest.Document = '/relative' then
  begin
    AResponse.Redirect('/echo?a=1');
  end
  else if ARequest.Document = '/away' then
  begin
    AResponse.Redirect(OtherUrl('/echo'));
  end
  else if ARequest.Document = '/loop' then
  begin
    AResponse.Redirect('/loop');
  end
  else if ARequest.Document = '/file' then
  begin
    AResponse.Redirect('file:///etc/passwd');
  end
  else if ARequest.Document = '/magnet' then
  begin
    AResponse.Redirect('magnet:?xt=urn:btih:0123&dn=a%20b');
  end
  else if ARequest.Document = '/large' then
  begin
    AResponse.ContentText := StringOfChar('x', 200000);
  end
  else if ARequest.Document = '/slow' then
  begin
    AResponse.ContentLength := cSlowParts;
    AResponse.WriteHeader;
    for i := 1 to cSlowParts do
    begin
      AContext.Connection.IOHandler.Write('x');
      Sleep(cSlowPartMs);
    end;
  end;
end;

procedure THttpTests.ExpectFailure(const AUrl: string; const AFailure: TWebFailure);
begin
  try
    FClient.Get(AUrl);
  except
    on E: EWebError do
    begin
      Assert.IsTrue(E.Failure = AFailure, E.Message);
      Assert.IsFalse(E.Message.Contains('?'), E.Message);
      exit;
    end;
  end;
  Assert.Fail('no error');
end;

procedure THttpTests.ReadsTextAndHeaders;
var
  lAnswer: TWebAnswer;
begin
  lAnswer := FClient.Get(Url('/echo?q=x%26y'));
  Assert.IsTrue(lAnswer.IsOk);
  Assert.AreEqual('hush|mvrTests/1.0|q=x%26y|caf'#$E9, lAnswer.Text);
  Assert.AreEqual('text/plain', lAnswer.ContentType);
  lAnswer.Body := [$63, $E9];
  Assert.AreEqual('c'#$E9, lAnswer.Text, 'Latin-1');
  lAnswer.Body := [$EF, $BB, $BF, $63];
  Assert.AreEqual('c', lAnswer.Text, 'BOM');
end;

procedure THttpTests.StatusIsAnAnswer;
var
  lAnswer: TWebAnswer;
begin
  lAnswer := FClient.Get(Url('/busy'));
  Assert.AreEqual(429, lAnswer.StatusCode);
  Assert.IsFalse(lAnswer.IsOk);
  Assert.AreEqual(7, lAnswer.RetryAfterSec);
  Assert.AreEqual('slow down', lAnswer.Text);
end;

procedure THttpTests.ReadsCookiesButKeepsNone;
var
  lAnswer: TWebAnswer;
begin
  Assert.AreEqual('', FClient.Get(Url('/busy')).Cookies);
  lAnswer := FClient.Get(Url('/cookies'));
  Assert.AreEqual('SID=ab/c+d=; other=2', lAnswer.Cookies);
  Assert.AreEqual('|', FClient.Get(Url('/cookies')).Text);
  FClient.AddHeader('Cookie', lAnswer.Cookies);
  Assert.AreEqual('|' + lAnswer.Cookies, FClient.Get(Url('/cookies')).Text);
end;

procedure THttpTests.FollowsRedirects;
begin
  Assert.IsTrue(FClient.Get(Url('/relative')).Text.StartsWith('hush|mvrTests/1.0|a=1|'));
end;

procedure THttpTests.KeepsHeadersFromAnotherHost;
begin
  // Another port is another server.
  Assert.IsTrue(FClient.Get(Url('/away')).Text.StartsWith('|mvrTests/1.0|'));
end;

procedure THttpTests.StopsARedirectLoop;
begin
  ExpectFailure(Url('/loop'), TWebFailure.BadRedirect);
end;

procedure THttpTests.RefusesABadRedirect;
begin
  ExpectFailure(Url('/file'), TWebFailure.BadRedirect);
  ExpectFailure(Url('/magnet'), TWebFailure.BadRedirect);
  try
    FClient.Get(Url('/magnet'));
  except
    on E: EWebError do
      Assert.AreEqual('magnet:?xt=urn:btih:0123&dn=a%20b', E.Location);
  end;
end;

procedure THttpTests.StopsATooLargeAnswer;
begin
  FClient.MaxBytes := 100000;
  ExpectFailure(Url('/large'), TWebFailure.TooLarge);
  FClient.MaxBytes := 200000;
  Assert.AreEqual(200000, Integer(Length(FClient.Get(Url('/large')).Body)));
end;

procedure THttpTests.TimeLimitCoversASlowBody;
var
  lStartMs: Int64;
begin
  FClient.TimeoutMs := 700;
  lStartMs := Int64(MonotonicMs);
  ExpectFailure(Url('/slow'), TWebFailure.Timeout);
  Assert.IsTrue(Int64(MonotonicMs) - lStartMs < 2500, 'stopped too late');
end;

procedure THttpTests.ErrorsDoNotShowTheUrl;
var
  lUrl: string;
begin
  lUrl := OtherUrl('/x?apikey=hush');
  FOther.Active := False;
  try
    FClient.Get(lUrl);
    Assert.Fail('no error');
  except
    on E: EWebError do
    begin
      Assert.IsTrue(E.Failure in [TWebFailure.NoConnection, TWebFailure.Timeout]);
      Assert.IsFalse(E.Message.Contains('hush'), E.Message);
      Assert.IsFalse(E.Detail.Contains('hush'), E.Detail);
      Assert.AreEqual('127.0.0.1', E.Host);
    end;
  end;
end;

procedure THttpTests.RefusesOtherSchemes;
begin
  ExpectFailure('file:///etc/passwd', TWebFailure.BadUrl);
  ExpectFailure('ftp://host/', TWebFailure.BadUrl);
  ExpectFailure('', TWebFailure.BadUrl);
end;

procedure THttpTests.EncodesQueries;
begin
  Assert.AreEqual('a%20b%26c%2B%C3%A9~', TWebClient.Encode('a b&c+'#$E9'~'));
  Assert.AreEqual('http://h/?q=a%2Fb', TWebClient.AddQuery('http://h/', 'q', 'a/b'));
  Assert.AreEqual('http://h/?q=1&r=2', TWebClient.AddQuery('http://h/?q=1', 'r', '2'));
end;

procedure THttpTests.PostsABody;
var
  lBody: TBytes;
begin
  SetLength(lBody, 300000);
  Assert.AreEqual('POST|hush|application/json|300000',
    FClient.Post(Url('/post'), lBody, 'application/json').Text);
end;

procedure THttpTests.SendsAnyMethod;
var
  lBody: TBytes;
begin
  lBody := TEncoding.UTF8.GetBytes('{}');
  Assert.AreEqual('PUT|hush|application/json|2', FClient.Send('put', Url('/post'), lBody, 'application/json').Text);
  Assert.StartsWith('hush|', FClient.Send('DELETE', Url('/echo')).Text);
  Assert.AreEqual(302, FClient.Send('DELETE', Url('/away')).StatusCode);
end;

procedure THttpTests.DoesNotFollowARedirectOfAPost;
var
  lAnswer: TWebAnswer;
begin
  lAnswer := FClient.Post(Url('/away'), TEncoding.UTF8.GetBytes('secret'), 'text/plain');
  Assert.AreEqual(302, lAnswer.StatusCode);
end;

initialization
  TDUnitX.RegisterTestFixture(THttpTests);

end.
