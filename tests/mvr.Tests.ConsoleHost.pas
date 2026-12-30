unit mvr.Tests.ConsoleHost;

{ Tests of mvr.Core.ConsoleHost: the exit code of a worker that ends by itself. The stop signals are not sent here:
  they would reach the test program itself. The console mode is put back, because Run switches QuickEdit off. }

interface

uses
  Winapi.Windows,
  DUnitX.TestFramework;

type
  [TestFixture]
  TConsoleHostTests = class
  private
    FInput: THandle;
    FMode: DWORD;
    FHasMode: Boolean;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;
    [Test]
    procedure WorkerThatEndsGivesZero;
    [Test]
    procedure FailedStartGivesOne;
  end;

implementation

uses
  System.SysUtils,
  mvr.Core.ConsoleHost,
  mvr.Core.Worker;

type
  TShortWorker = class(TWorkerRunner)
  private
    FMustFail: Boolean;
  protected
    procedure Startup; override;
    procedure Run; override;
    procedure Shutdown; override;
  end;

procedure TShortWorker.Startup;
begin
  if FMustFail then
  begin
    raise Exception.Create('no start');
  end;
end;

procedure TShortWorker.Run;
begin
  // Ends at once.
end;

procedure TShortWorker.Shutdown;
begin
  // Nothing to free.
end;

procedure TConsoleHostTests.Setup;
begin
  FInput := GetStdHandle(STD_INPUT_HANDLE);
  FHasMode := (FInput <> INVALID_HANDLE_VALUE) and GetConsoleMode(FInput, FMode);
end;

procedure TConsoleHostTests.TearDown;
begin
  if FHasMode then
  begin
    SetConsoleMode(FInput, FMode);
  end;
end;

procedure TConsoleHostTests.WorkerThatEndsGivesZero;
begin
  Assert.AreEqual(TConsoleHost.cExitCodeOk, TConsoleHost.Run(TShortWorker.Create));
  Assert.IsFalse(TConsoleHost.IsStopRequested);
end;

procedure TConsoleHostTests.FailedStartGivesOne;
var
  lWorker: TShortWorker;
begin
  lWorker := TShortWorker.Create;
  lWorker.FMustFail := True;
  Assert.AreEqual(TConsoleHost.cExitCodeFailed, TConsoleHost.Run(lWorker));
end;

initialization
  TDUnitX.RegisterTestFixture(TConsoleHostTests);

end.
