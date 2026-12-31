program mvrCommonTests;

{ DUnitX console runner for mvrCommon. Build and run with build.cmd in the repository root (exit code = number of
  failed tests). Every unit in src\ is used here, so this project also proves that all of them compile. }

{$APPTYPE CONSOLE}
{$STRONGLINKTYPES ON}

uses
  {$IFDEF MSWINDOWS}
  mvr.Win.DllSearch,
  {$ENDIF}
  System.SysUtils,
  DUnitX.Loggers.Console,
  DUnitX.TestFramework,
  mvr.Core.AuthThrottle,
  mvr.Core.Backoff,
  mvr.Core.CallbackGuard,
  mvr.Core.Config,
  mvr.Core.Connection,
  mvr.Core.ConsoleHost,
  mvr.Core.Crypto,
  mvr.Core.Files,
  mvr.Core.Lang,
  mvr.Core.Log,
  mvr.Core.LogRing,
  mvr.Core.Paths,
  mvr.Core.Time,
  mvr.Core.UpdateCheck,
  mvr.Core.Url,
  mvr.Core.Version,
  mvr.Core.Http,
  mvr.Core.Web,
  mvr.Core.Worker,
  mvr.Core.Xml,
  {$IFDEF MSWINDOWS}
  mvr.Win.Autostart,
  mvr.Win.ConsoleHost,
  mvr.Win.EventLog,
  mvr.Win.FolderSecurity,
  mvr.Win.Http,
  mvr.Win.PinnedDll,
  mvr.Win.Shell,
  mvr.Win.SingleInstance,
  mvr.Win.StackTrace,
  mvr.Win.UpdateCheck,
  mvr.UI.Theme,
  {$ENDIF}
  mvr.Tests.Core in 'mvr.Tests.Core.pas',
  mvr.Tests.Config in 'mvr.Tests.Config.pas',
  mvr.Tests.Connection in 'mvr.Tests.Connection.pas',
  mvr.Tests.ConsoleHost in 'mvr.Tests.ConsoleHost.pas',
  mvr.Tests.Paths in 'mvr.Tests.Paths.pas',
  mvr.Tests.Web in 'mvr.Tests.Web.pas',
  mvr.Tests.Xml in 'mvr.Tests.Xml.pas',
  mvr.Tests.Http in 'mvr.Tests.Http.pas',
  mvr.Tests.Security in 'mvr.Tests.Security.pas',
  mvr.Tests.Runtime in 'mvr.Tests.Runtime.pas';

var
  lRunner: ITestRunner;
  lResults: IRunResults;
begin
  try
    TDUnitX.CheckCommandLine;
    lRunner := TDUnitX.CreateRunner;
    lRunner.UseRTTI := True;
    lRunner.FailsOnNoAsserts := True;
    lRunner.AddLogger(TDUnitXConsoleLogger.Create(True));
    lResults := lRunner.Execute;
    System.ExitCode := lResults.FailureCount + lResults.ErrorCount;
  except
    on E: Exception do
    begin
      Writeln(E.ClassName, ': ', E.Message);
      System.ExitCode := 1;
    end;
  end;
end.
