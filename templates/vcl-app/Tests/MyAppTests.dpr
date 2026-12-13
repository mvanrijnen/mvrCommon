program MyAppTests;

// DUnitX console tests. The search path has mvrCommon src\core and src\win but not src\ui, so no VCL gets in.

{$APPTYPE CONSOLE}
{$STRONGLINKTYPES ON}

uses
  System.SysUtils,
  DUnitX.Loggers.Console,
  DUnitX.TestFramework,
  MyApp.Core.Settings in '..\Source\MyApp.Core.Settings.pas',
  MyApp.Tests.Settings in 'MyApp.Tests.Settings.pas';

var
  lLogger: ITestLogger;
  lResults: IRunResults;
  lRunner: ITestRunner;
begin
  try
    TDUnitX.CheckCommandLine;
    lRunner := TDUnitX.CreateRunner;
    lRunner.UseRTTI := True;
    lRunner.FailsOnNoAsserts := False;
    lLogger := TDUnitXConsoleLogger.Create(True);
    lRunner.AddLogger(lLogger);
    lResults := lRunner.Execute;
    if not lResults.AllPassed then
      System.ExitCode := EXIT_ERRORS;
  except
    on E: Exception do
    begin
      Writeln(E.ClassName, ': ', E.Message);
      System.ExitCode := EXIT_ERRORS;
    end;
  end;
end.
