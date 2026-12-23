unit mvr.Tests.Runtime;

{ Tests of the runtime units: Files, Log, LogRing, StackTrace, CallbackGuard, Worker, Theme (pure parts). They use a temporary
  folder that is removed afterwards. }

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TFilesTests = class
  private
    FDir: string;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;
    [Test]
    procedure WriteAndReadText;
    [Test]
    procedure KeepBackup;
    [Test]
    procedure FailedWriteLeavesNoTemp;
    [Test]
    procedure RecoverTakesOverOrphanTemp;
    [Test]
    procedure RecoverDropsTempWhenTargetExists;
    [Test]
    procedure SeedFileOnlyOnce;
  end;

  [TestFixture]
  TLogTests = class
  private
    FDir: string;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;
    [Test]
    procedure WritesAndFiltersLevels;
    [Test]
    procedure RotatesAtMaxSize;
    [Test]
    procedure RotationKeepsBackupsWhileFileIsHeldOpen;
    [Test]
    procedure RotationFinishesAnInterruptedOne;
    [Test]
    procedure RingKeepsNewestLines;
    [Test]
    procedure RingFiltersAndLimits;
    [Test]
    procedure ClearEmptiesAndDropsBackups;
    [Test]
    procedure StackTraceNamesModuleAndCapturesFrames;
  end;

  [TestFixture]
  TThreadingTests = class
  public
    [Test]
    procedure CallbackGuardInvalidates;
    [Test]
    procedure WorkerRunsAndStops;
    [Test]
    procedure WorkerReportsFailedStart;
  end;

  [TestFixture]
  TThemeTests = class
  public
    [Test]
    procedure DarkColorsAreRecognised;
    [Test]
    procedure ThemeNamesRoundTrip;
  end;

implementation

uses
  System.Classes,
  System.IOUtils,
  System.SyncObjs,
  System.SysUtils,
  mvr.Core.CallbackGuard,
  mvr.Core.Files,
  mvr.Core.Log,
  mvr.Core.LogRing,
  mvr.Core.Worker,
  mvr.Win.StackTrace,
  mvr.UI.Theme;

function NewTempDir: string;
begin
  Result := TPath.Combine(TPath.GetTempPath, 'mvrCommonTests-' + TGUID.NewGuid.ToString);
  ForceDirectories(Result);
end;

{ TFilesTests }

procedure TFilesTests.Setup;
begin
  FDir := NewTempDir;
end;

procedure TFilesTests.TearDown;
begin
  TDirectory.Delete(FDir, True);
end;

procedure TFilesTests.WriteAndReadText;
var
  lFile: string;
  lText: string;
begin
  lFile := TPath.Combine(FDir, 'sub\a.json');
  TAtomicFile.WriteText(lFile, 'één {"x":1}');
  Assert.AreEqual('één {"x":1}', TAtomicFile.ReadText(lFile));
  Assert.IsFalse(FileExists(lFile + TAtomicFile.scTempSuffix));
  Assert.IsFalse(TAtomicFile.TryReadText(TPath.Combine(FDir, 'missing'), lText));
  Assert.AreEqual('', lText);
end;

procedure TFilesTests.KeepBackup;
var
  lFile: string;
begin
  lFile := TPath.Combine(FDir, 'b.txt');
  TAtomicFile.WriteText(lFile, 'old');
  TAtomicFile.WriteText(lFile, 'new', True);
  Assert.AreEqual('new', TAtomicFile.ReadText(lFile));
  Assert.AreEqual('old', TAtomicFile.ReadText(lFile + TAtomicFile.scBackupSuffix));
end;

procedure TFilesTests.FailedWriteLeavesNoTemp;
var
  lFile: string;
begin
  // The replace fails (the target is a directory): the error reaches the caller and no .tmp stays behind.
  lFile := TPath.Combine(FDir, 'busy');
  ForceDirectories(lFile);
  Assert.WillRaise(
    procedure
    begin
      TAtomicFile.WriteText(lFile, 'x');
    end);
  Assert.IsFalse(FileExists(lFile + TAtomicFile.scTempSuffix));
end;

procedure TFilesTests.RecoverTakesOverOrphanTemp;
var
  lFile: string;
begin
  lFile := TPath.Combine(FDir, 'c.txt');
  TFile.WriteAllText(lFile + TAtomicFile.scTempSuffix, 'saved');
  Assert.IsTrue(TAtomicFile.RecoverInterruptedSave(lFile));
  Assert.AreEqual('saved', TAtomicFile.ReadText(lFile));
end;

procedure TFilesTests.RecoverDropsTempWhenTargetExists;
var
  lFile: string;
begin
  lFile := TPath.Combine(FDir, 'd.txt');
  TFile.WriteAllText(lFile, 'complete');
  TFile.WriteAllText(lFile + TAtomicFile.scTempSuffix, 'half');
  Assert.IsFalse(TAtomicFile.RecoverInterruptedSave(lFile));
  Assert.AreEqual('complete', TAtomicFile.ReadText(lFile));
  Assert.IsFalse(FileExists(lFile + TAtomicFile.scTempSuffix));
end;

procedure TFilesTests.SeedFileOnlyOnce;
var
  lSample: string;
  lTarget: string;
begin
  lSample := TPath.Combine(FDir, 'config.sample.json');
  lTarget := TPath.Combine(FDir, 'data\config.json');
  TFile.WriteAllText(lSample, 'sample');
  Assert.IsTrue(TAppPaths.SeedFile(lSample, lTarget));
  TFile.WriteAllText(lTarget, 'edited');
  Assert.IsFalse(TAppPaths.SeedFile(lSample, lTarget));
  Assert.AreEqual('edited', TFile.ReadAllText(lTarget));
end;

{ TLogTests }

procedure TLogTests.Setup;
begin
  FDir := NewTempDir;
end;

procedure TLogTests.TearDown;
begin
  TDirectory.Delete(FDir, True);
end;

procedure TLogTests.WritesAndFiltersLevels;
var
  lLogger: TLogger;
  lLines: TArray<string>;
begin
  lLogger := TLogger.Create(TPath.Combine(FDir, 'logs\app.log'));
  try
    lLogger.Debug('hidden');
    lLogger.Info('shown %d', [1]);
    lLogger.Error('bad');
  finally
    lLogger.Free;
  end;
  lLines := TFile.ReadAllLines(TPath.Combine(FDir, 'logs\app.log'));
  Assert.AreEqual(2, Integer(Length(lLines)));
  Assert.Contains(lLines[0], 'shown 1');
  Assert.Contains(lLines[1], 'bad');
end;

procedure TLogTests.RotatesAtMaxSize;
var
  lLogger: TLogger;
  i: Integer;
begin
  lLogger := TLogger.Create(TPath.Combine(FDir, 'r.log'));
  try
    lLogger.MaxSizeBytes := 1000;
    lLogger.BackupCount := 2;
    for i := 1 to 200 do
    begin
      lLogger.Info('line %d with some padding to fill the file', [i]);
    end;
  finally
    lLogger.Free;
  end;
  Assert.IsTrue(FileExists(TPath.Combine(FDir, 'r.1.log')));
  Assert.IsTrue(FileExists(TPath.Combine(FDir, 'r.2.log')));
  Assert.IsFalse(FileExists(TPath.Combine(FDir, 'r.3.log')));
  Assert.IsTrue(TFile.GetSize(TPath.Combine(FDir, 'r.log')) < 1200);
end;

procedure TLogTests.RotationKeepsBackupsWhileFileIsHeldOpen;
var
  lLogger: TLogger;
  lReader: TFileStream;
  lFile: string;
  i: Integer;
begin
  lFile := TPath.Combine(FDir, 'h.log');
  TFile.WriteAllText(lFile, StringOfChar('x', 2000));
  TFile.WriteAllText(TPath.Combine(FDir, 'h.1.log'), 'one');
  TFile.WriteAllText(TPath.Combine(FDir, 'h.2.log'), 'two');
  lLogger := TLogger.Create(lFile);
  try
    lLogger.MaxSizeBytes := 1000;
    lLogger.BackupCount := 2;
    // A Delphi file stream never shares delete access, so the rename of the log file fails while it is open.
    lReader := TFileStream.Create(lFile, fmOpenRead or fmShareDenyNone);
    try
      for i := 1 to 5 do
      begin
        lLogger.Info('held %d', [i]);
      end;
    finally
      lReader.Free;
    end;
    Assert.AreEqual('one', TFile.ReadAllText(TPath.Combine(FDir, 'h.1.log')));
    Assert.AreEqual('two', TFile.ReadAllText(TPath.Combine(FDir, 'h.2.log')));
    Assert.Contains(TFile.ReadAllText(lFile), 'held 5');
    lLogger.Info('released');
  finally
    lLogger.Free;
  end;
  Assert.Contains(TFile.ReadAllText(TPath.Combine(FDir, 'h.1.log')), 'held 5');
  Assert.AreEqual('one', TFile.ReadAllText(TPath.Combine(FDir, 'h.2.log')));
  Assert.Contains(TFile.ReadAllText(lFile), 'released');
  Assert.IsFalse(FileExists(TPath.Combine(FDir, 'h.0.log')));
end;

procedure TLogTests.RotationFinishesAnInterruptedOne;
var
  lLogger: TLogger;
  lFile: string;
begin
  lFile := TPath.Combine(FDir, 'i.log');
  TFile.WriteAllText(lFile, StringOfChar('x', 2000));
  TFile.WriteAllText(TPath.Combine(FDir, 'i.0.log'), 'pending');
  lLogger := TLogger.Create(lFile);
  try
    lLogger.MaxSizeBytes := 1000;
    lLogger.BackupCount := 2;
    lLogger.Info('first');
    Assert.AreEqual('pending', TFile.ReadAllText(TPath.Combine(FDir, 'i.1.log')));
    lLogger.Info('second');
  finally
    lLogger.Free;
  end;
  Assert.Contains(TFile.ReadAllText(TPath.Combine(FDir, 'i.1.log')), 'first');
  Assert.AreEqual('pending', TFile.ReadAllText(TPath.Combine(FDir, 'i.2.log')));
  Assert.Contains(TFile.ReadAllText(lFile), 'second');
end;

procedure TLogTests.ClearEmptiesAndDropsBackups;
var
  lLogger: TLogger;
  i: Integer;
begin
  lLogger := TLogger.Create(TPath.Combine(FDir, 'c.log'));
  try
    lLogger.MaxSizeBytes := 500;
    for i := 1 to 50 do
    begin
      lLogger.Info('line %d with some padding to fill the file', [i]);
    end;
    Assert.IsTrue(FileExists(TPath.Combine(FDir, 'c.1.log')));
    Assert.IsTrue(lLogger.Clear);
    Assert.AreEqual(Int64(0), TFile.GetSize(TPath.Combine(FDir, 'c.log')));
    Assert.IsFalse(FileExists(TPath.Combine(FDir, 'c.1.log')));
    lLogger.Info('after');
  finally
    lLogger.Free;
  end;
  Assert.Contains(TFile.ReadAllText(TPath.Combine(FDir, 'c.log')), 'after');
end;

procedure TLogTests.StackTraceNamesModuleAndCapturesFrames;
var
  lText: string;
  lExe: string;
begin
  lExe := ExtractFileName(ParamStr(0));
  Assert.StartsWith(lExe + '+$', TStackTrace.AddressText(@TStackTrace.AddressText));
  TStackTrace.Install;
  Assert.IsTrue(TStackTrace.IsInstalled);
  lText := '';
  try
    raise EAbort.Create('test');
  except
    on E: EAbort do
    begin
      lText := TStackTrace.ExceptionText('ctx', E);
    end;
  end;
  Assert.StartsWith('ctx: EAbort: test, address ' + lExe + '+$', lText);
  Assert.Contains(lText, 'Stack:' + sLineBreak + '    ' + lExe + '+$');
end;

procedure TLogTests.RingKeepsNewestLines;
var
  lRing: TLogRing;
  lLines: TArray<TLogRingLine>;
  i: Integer;
begin
  lRing := TLogRing.Create(5);
  try
    for i := 1 to 8 do
    begin
      lRing.Add(TLogLevel.Info, IntToStr(i));
    end;
    lLines := lRing.Since(0);
    Assert.AreEqual(5, Integer(Length(lLines)));
    Assert.AreEqual('4', lLines[0].Text);
    Assert.AreEqual(Int64(8), lLines[4].Seq);
    Assert.AreEqual(Int64(8), lRing.LastSeq);
    Assert.AreEqual(1, Integer(Length(lRing.Since(7))));
    Assert.AreEqual(0, Integer(Length(lRing.Since(8))));
  finally
    lRing.Free;
  end;
end;

procedure TLogTests.RingFiltersAndLimits;
var
  lRing: TLogRing;
  lLines: TArray<TLogRingLine>;
begin
  lRing := TLogRing.Create(10);
  try
    lRing.Add(TLogLevel.Debug, 'a');
    lRing.Add(TLogLevel.Error, 'b');
    lRing.Add(TLogLevel.Warning, 'c');
    lRing.Add(TLogLevel.Error, 'd');
    lLines := lRing.Since(0, TLogLevel.Warning);
    Assert.AreEqual(3, Integer(Length(lLines)));
    lLines := lRing.Since(0, TLogLevel.Debug, 2);
    Assert.AreEqual(2, Integer(Length(lLines)));
    Assert.AreEqual('c', lLines[0].Text, 'AMax keeps the newest lines');
  finally
    lRing.Free;
  end;
end;

{ TThreadingTests }

type
  TTestWorker = class(TWorkerRunner)
  private
    FFailStart: Boolean;
    FShutdownCalled: Boolean;
  protected
    procedure Startup; override;
    procedure Shutdown; override;
  end;

procedure TTestWorker.Startup;
begin
  if FFailStart then
    raise EInvalidOperation.Create('no config');
end;

procedure TTestWorker.Shutdown;
begin
  FShutdownCalled := True;
end;

procedure TThreadingTests.CallbackGuardInvalidates;
var
  lGuard: ICallbackGuard;
begin
  lGuard := NewCallbackGuard;
  Assert.IsTrue(lGuard.IsValid);
  lGuard.Invalidate;
  Assert.IsFalse(lGuard.IsValid);
end;

procedure TThreadingTests.WorkerRunsAndStops;
var
  lWorker: TTestWorker;
begin
  lWorker := TTestWorker.Create;
  try
    lWorker.Start;
    Assert.IsTrue(lWorker.WaitStartDone(5000));
    Assert.AreEqual(TWorkerState.Running, lWorker.State);
    Assert.IsTrue(lWorker.StopAndWait(5000));
    Assert.AreEqual(TWorkerState.Stopped, lWorker.State);
    Assert.IsTrue(lWorker.FShutdownCalled);
  finally
    lWorker.Free;
  end;
end;

procedure TThreadingTests.WorkerReportsFailedStart;
var
  lWorker: TTestWorker;
begin
  lWorker := TTestWorker.Create;
  try
    lWorker.FFailStart := True;
    lWorker.Start;
    Assert.IsFalse(lWorker.WaitStartDone(5000));
    lWorker.WaitFor;
    Assert.AreEqual(TWorkerState.Failed, lWorker.State);
    Assert.Contains(lWorker.LastError, 'no config');
    Assert.IsFalse(lWorker.FShutdownCalled, 'Shutdown only runs after a successful Startup');
  finally
    lWorker.Free;
  end;
end;

{ TThemeTests }

procedure TThemeTests.DarkColorsAreRecognised;
begin
  // Colours as $00BBGGRR (TColorRef).
  Assert.IsTrue(IsDarkColor($00000000), 'black');
  Assert.IsTrue(IsDarkColor($00202020), 'dark grey');
  Assert.IsFalse(IsDarkColor($00FFFFFF), 'white');
  Assert.IsFalse(IsDarkColor($00F0F0F0), 'light grey');
  Assert.IsTrue(IsDarkColor($00FF0000), 'pure blue is dark');
  Assert.IsFalse(IsDarkColor($0000FFFF), 'yellow is light');
end;

procedure TThemeTests.ThemeNamesRoundTrip;
var
  lTheme: TUiTheme;
begin
  for lTheme := Low(TUiTheme) to High(TUiTheme) do
  begin
    Assert.AreEqual(Ord(lTheme), Ord(UiThemeFromName(cUiThemeNames[lTheme])));
  end;
  Assert.AreEqual(Ord(TUiTheme.System), Ord(UiThemeFromName('unknown')));
end;

initialization
  TDUnitX.RegisterTestFixture(TFilesTests);
  TDUnitX.RegisterTestFixture(TLogTests);
  TDUnitX.RegisterTestFixture(TThreadingTests);
  TDUnitX.RegisterTestFixture(TThemeTests);

end.
