unit mvr.Tests.Connection;

{ mvr.Core.Connection against a small local server. A valid certificate needs the internet, so here TLS is only tested
  against a server that does not know it. Tried by hand on Windows and Debian 12: example.com, and the bad certificates
  of badssl.com. }

interface

uses
  DUnitX.TestFramework,
  IdContext,
  IdTCPServer;

type
  [TestFixture]
  TConnectionTests = class
  private
    FServer: TIdTCPServer;
    procedure Answer(AContext: TIdContext);
    function Port: Word;
  public
    [Setup]
    procedure SetUp;
    [TearDown]
    procedure TearDown;
    [Test]
    procedure SendsAndReceives;
    [Test]
    procedure SeesTheEnd;
    [Test]
    procedure StopsWaiting;
    [Test]
    procedure CanBeAbortedFromAnotherThread;
    [Test]
    procedure SaysWhyItCannotConnect;
    [Test]
    procedure RefusesAServerWithoutTls;
  end;

implementation

uses
  System.Classes,
  System.SysUtils,
  IdGlobal,
  IdSocketHandle,
  mvr.Core.Connection,
  mvr.Core.Time;

procedure TConnectionTests.SetUp;
var
  lBinding: TIdSocketHandle;
begin
  FServer := TIdTCPServer.Create(nil);
  lBinding := FServer.Bindings.Add;
  lBinding.IP := '127.0.0.1';
  lBinding.Port := 0;
  FServer.OnExecute := Answer;
  FServer.Active := True;
end;

procedure TConnectionTests.TearDown;
begin
  FreeAndNil(FServer);
end;

procedure TConnectionTests.Answer(AContext: TIdContext);
var
  lLine: string;
  lBytes: TIdBytes;
begin
  lLine := AContext.Connection.IOHandler.ReadLn;
  if lLine = 'bye' then
  begin
    AContext.Connection.Disconnect;
  end
  else if lLine = 'big' then
  begin
    SetLength(lBytes, 1000000);
    FillChar(lBytes[0], Length(lBytes), 7);
    AContext.Connection.IOHandler.Write(lBytes);
  end
  else if lLine <> 'wait' then
  begin
    AContext.Connection.IOHandler.WriteLn('you said ' + lLine);
  end;
end;

function TConnectionTests.Port: Word;
begin
  Result := FServer.Bindings[0].Port;
end;

procedure TConnectionTests.SendsAndReceives;
var
  lConnection: TNetConnection;
  lBuffer: TBytes;
  lCount: Integer;
  lTotal: Integer;
begin
  SetLength(lBuffer, 100000);
  lConnection := TNetConnection.Create(TConnectionOptions.Create('localhost', Port, False));
  try
    lConnection.Write(TEncoding.ASCII.GetBytes('hello'#13#10));
    lCount := lConnection.Read(lBuffer[0], Length(lBuffer));
    Assert.AreEqual('you said hello'#13#10, TEncoding.ASCII.GetString(lBuffer, 0, lCount));
    lConnection.Write(TEncoding.ASCII.GetBytes('big'#13#10));
    lTotal := 0;
    while lTotal < 1000000 do
    begin
      lCount := lConnection.Read(lBuffer[0], Length(lBuffer));
      Assert.AreEqual(7, Integer(lBuffer[lCount - 1]));
      Inc(lTotal, lCount);
    end;
    Assert.AreEqual(1000000, lTotal);
  finally
    FreeAndNil(lConnection);
  end;
end;

procedure TConnectionTests.SeesTheEnd;
var
  lConnection: TNetConnection;
  lByte: Byte;
begin
  lConnection := TNetConnection.Create(TConnectionOptions.Create('127.0.0.1', Port, False));
  try
    lConnection.Write(TEncoding.ASCII.GetBytes('bye'#13#10));
    Assert.AreEqual(0, lConnection.Read(lByte, 1));
  finally
    FreeAndNil(lConnection);
  end;
end;

// Runs AAction and returns why it failed.
function FailureOf(const AAction: TProc): TConnectionFailure;
begin
  Result := TConnectionFailure.NotFound;
  try
    AAction();
    Assert.Fail('Error expected');
  except
    on E: EConnectionError do
    begin
      Assert.AreNotEqual('', E.Message);
      Result := E.Failure;
    end;
  end;
end;

procedure TConnectionTests.StopsWaiting;
var
  lOptions: TConnectionOptions;
  lConnection: TNetConnection;
  lStartedMs: UInt64;
begin
  lOptions := TConnectionOptions.Create('127.0.0.1', Port, False);
  lOptions.IdleTimeoutMs := 300;
  lConnection := TNetConnection.Create(lOptions);
  try
    lStartedMs := MonotonicMs;
    Assert.IsTrue(FailureOf(
      procedure
      var
        lByte: Byte;
      begin
        lConnection.Read(lByte, 1);
      end) = TConnectionFailure.TimedOut);
    Assert.IsTrue(MonotonicMs - lStartedMs < 5000);
  finally
    FreeAndNil(lConnection);
  end;
end;

procedure TConnectionTests.CanBeAbortedFromAnotherThread;
var
  lConnection: TNetConnection;
  lThread: TThread;
  lStartedMs: UInt64;
begin
  lConnection := TNetConnection.Create(TConnectionOptions.Create('127.0.0.1', Port, False));
  try
    lStartedMs := MonotonicMs;
    lThread := TThread.CreateAnonymousThread(
      procedure
      begin
        Sleep(200);
        lConnection.Abort;
      end);
    lThread.FreeOnTerminate := False;
    try
      lThread.Start;
      Assert.IsTrue(FailureOf(
        procedure
        var
          lByte: Byte;
        begin
          lConnection.Read(lByte, 1);
        end) = TConnectionFailure.Closed);
      Assert.IsTrue(MonotonicMs - lStartedMs < 5000);
      lThread.WaitFor;
    finally
      FreeAndNil(lThread);
    end;
  finally
    FreeAndNil(lConnection);
  end;
end;

procedure TConnectionTests.SaysWhyItCannotConnect;
var
  lPort: Word;
begin
  Assert.IsTrue(FailureOf(
    procedure
    begin
      TNetConnection.Create(TConnectionOptions.Create('no-such-host.invalid', 119, False)).Free;
    end) = TConnectionFailure.NotFound);
  lPort := Port;
  FServer.Active := False;
  Assert.IsTrue(FailureOf(
    procedure
    begin
      TNetConnection.Create(TConnectionOptions.Create('127.0.0.1', lPort, False)).Free;
    end) = TConnectionFailure.Refused);
end;

procedure TConnectionTests.RefusesAServerWithoutTls;
var
  lOptions: TConnectionOptions;
begin
  lOptions := TConnectionOptions.Create('127.0.0.1', Port, True);
  lOptions.IdleTimeoutMs := 2000;
  Assert.IsTrue(FailureOf(
    procedure
    begin
      TNetConnection.Create(lOptions).Free;
    end) in [TConnectionFailure.Secure, TConnectionFailure.TimedOut, TConnectionFailure.Closed]);
end;

initialization
  TDUnitX.RegisterTestFixture(TConnectionTests);

end.
