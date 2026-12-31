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
    procedure RecoverNeverUsesAnUnfinishedWrite;
    [Test]
    procedure RestrictedFolderIsForAdminsOnly;
    [Test]
    procedure SeedFileOnlyOnce;
    [Test]
    procedure FileNameWithoutFolder;
    [Test]
    procedure MoverMovesAndCopies;
    [Test]
    procedure MoverStopsWithoutATarget;
    [Test]
    procedure MoverLinks;
    [Test]
    procedure LockKeepsOthersOut;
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
    procedure OnLineGetsLinesTheFileCannotTake;
    [Test]
    procedure WrongFormatIsLoggedAndDoesNotRaise;
    [Test]
    procedure RingKeepsNewestLines;
    [Test]
    procedure RingFiltersAndLimits;
    [Test]
    procedure RingGivesAllLinesAfterARestart;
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
    [Test]
    procedure WorkerThatIsDoneCountsAsStarted;
    [Test]
    procedure MutexWithoutAccessIsAnotherInstance;
    [Test]
    procedure FailedHttpRequestHasAnError;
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
  Winapi.AccCtrl,
  Winapi.AclAPI,
  Winapi.Windows,
  System.Classes,
  System.IOUtils,
  System.SyncObjs,
  System.SysUtils,
  mvr.Core.CallbackGuard,
  mvr.Core.Files,
  mvr.Core.Log,
  mvr.Core.LogRing,
  mvr.Core.Worker,
  mvr.Win.FolderSecurity,
  mvr.Win.Http,
  mvr.Win.SingleInstance,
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

procedure TFilesTests.MoverMovesAndCopies;
var
  lSource: string;
  lTarget: string;
  lCopy: string;
  lLast: Int64;
begin
  lSource := TPath.Combine(FDir, 'large.bin');
  lTarget := TPath.Combine(TPath.Combine(FDir, 'new'), 'moved.bin');
  lCopy := TPath.Combine(TPath.Combine(FDir, 'other'), 'copy.bin');
  TFile.WriteAllText(lSource, StringOfChar('x', 3000000));
  Assert.IsTrue(TFileMover.Move(lSource, lTarget));
  Assert.IsFalse(FileExists(lSource));
  lLast := 0;
  Assert.IsTrue(TFileMover.Copy(lTarget, lCopy,
    function(const ACopied, ATotal: Int64): Boolean
    begin
      Assert.IsTrue(ACopied > lLast);
      Assert.AreEqual(Int64(3000000), ATotal);
      lLast := ACopied;
      Result := True;
    end));
  Assert.AreEqual(Int64(3000000), lLast);
  Assert.IsTrue(FileExists(lTarget));
  Assert.AreEqual(TFile.ReadAllText(lTarget), TFile.ReadAllText(lCopy));
  Assert.WillRaise(
    procedure
    begin
      TFileMover.Move(lSource, lCopy);
    end, EOSError);
  Assert.IsTrue(FileExists(lCopy));
end;

procedure TFilesTests.LockKeepsOthersOut;
var
  lFile: string;
  lFirst: TFileLock;
  lSecond: TFileLock;
begin
  lFile := TPath.Combine(FDir, 'app.lock');
  Assert.IsTrue(TFileLock.TryTake(lFile, lFirst));
  try
    {$IFDEF MSWINDOWS}
    Assert.IsFalse(TFileLock.TryTake(lFile, lSecond));
    Assert.IsNull(lSecond);
    {$ENDIF}
  finally
    FreeAndNil(lFirst);
  end;
  // The file is still there, the lock is not.
  Assert.IsTrue(FileExists(lFile));
  Assert.IsTrue(TFileLock.TryTake(lFile, lSecond));
  FreeAndNil(lSecond);
  Assert.IsFalse(TFileLock.TryTake(TPath.Combine(TPath.Combine(FDir, 'none'), 'app.lock'), lSecond));
end;

procedure TFilesTests.MoverLinks;
var
  lSource: string;
  lTarget: string;
begin
  lSource := TPath.Combine(FDir, 'source.bin');
  lTarget := TPath.Combine(TPath.Combine(FDir, 'linked'), 'target.bin');
  TFile.WriteAllText(lSource, 'one');
  Assert.IsTrue(TFileMover.TryLink(lSource, lTarget));
  Assert.AreEqual('one', TFile.ReadAllText(lTarget));
  // The same file under two names.
  TFile.AppendAllText(lSource, ' two');
  Assert.AreEqual('one two', TFile.ReadAllText(lTarget));
  Assert.IsTrue(TFileMover.TryLink(lSource, lTarget));
  TFile.Delete(lSource);
  Assert.AreEqual('one two', TFile.ReadAllText(lTarget));
  Assert.IsFalse(FileExists(lTarget + TFileMover.scPartSuffix));
  Assert.IsFalse(TFileMover.TryLink(lSource, lTarget));
  Assert.IsTrue(FileExists(lTarget));
end;

procedure TFilesTests.MoverStopsWithoutATarget;
var
  lSource: string;
  lTarget: string;
begin
  lSource := TPath.Combine(FDir, 'large.bin');
  lTarget := TPath.Combine(FDir, 'target.bin');
  TFile.WriteAllText(lSource, StringOfChar('x', 3000000));
  Assert.IsFalse(TFileMover.Copy(lSource, lTarget,
    function(const ACopied, ATotal: Int64): Boolean
    begin
      Result := False;
    end));
  Assert.IsFalse(FileExists(lTarget));
  Assert.IsFalse(FileExists(lTarget + TFileMover.scPartSuffix));
  Assert.IsTrue(FileExists(lSource));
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

procedure TFilesTests.RecoverNeverUsesAnUnfinishedWrite;
var
  lFile: string;
  lLock: TFileStream;
begin
  lFile := TPath.Combine(FDir, 'e.txt');
  // The name WriteText uses for its unfinished file: with that one locked it cannot write.
  lLock := TFileStream.Create(lFile + '.part', fmCreate or fmShareExclusive);
  try
    Assert.WillRaise(
      procedure
      begin
        TAtomicFile.WriteText(lFile, 'x');
      end, EFCreateError);
  finally
    lLock.Free;
  end;
  TFile.WriteAllText(lFile + '.part', 'half');
  Assert.IsFalse(TAtomicFile.RecoverInterruptedSave(lFile));
  Assert.IsFalse(FileExists(lFile));
  Assert.IsFalse(FileExists(lFile + '.part'));
end;

function ConvertSecurityDescriptorToStringSecurityDescriptorW(ADescriptor: PSecurityDescriptor; ARevision: DWORD;
  AInformation: SECURITY_INFORMATION; var AText: PWideChar; ALength: PDWORD): BOOL; stdcall; external 'advapi32.dll';

function ConvertStringSecurityDescriptorToSecurityDescriptorW(AText: PWideChar; ARevision: DWORD;
  var ADescriptor: PSecurityDescriptor; ASize: PDWORD): BOOL; stdcall; external 'advapi32.dll';

// The access list of a file or folder as SDDL text.
function AccessText(const AName: string): string;
var
  lDescriptor: PSecurityDescriptor;
  lDacl: PACL;
  lText: PWideChar;
begin
  Assert.AreEqual(DWORD(0), GetNamedSecurityInfo(PChar(AName), SE_FILE_OBJECT, DACL_SECURITY_INFORMATION, nil, nil,
    @lDacl, nil, @lDescriptor), AName);
  try
    Assert.IsTrue(ConvertSecurityDescriptorToStringSecurityDescriptorW(lDescriptor, 1, DACL_SECURITY_INFORMATION, lText,
      nil));
    Result := lText;
    LocalFree(HLOCAL(lText));
  finally
    LocalFree(HLOCAL(lDescriptor));
  end;
end;

// Opens a closed test folder again, so that a test run without administrator rights can delete it.
procedure ReopenFolder(const AFolder: string);
const
  cUnprotectedDacl = DWORD($20000000);
var
  lDescriptor: PSecurityDescriptor;
  lDacl: PACL;
  lIsPresent: BOOL;
  lIsDefaulted: BOOL;
begin
  if ConvertStringSecurityDescriptorToSecurityDescriptorW('D:(A;OICI;FA;;;WD)', 1, lDescriptor, nil) then
  begin
    GetSecurityDescriptorDacl(lDescriptor, lIsPresent, lDacl, lIsDefaulted);
    SetNamedSecurityInfo(PChar(AFolder), SE_FILE_OBJECT, DACL_SECURITY_INFORMATION or cUnprotectedDacl, nil, nil, lDacl,
      nil);
    LocalFree(HLOCAL(lDescriptor));
  end;
end;

procedure TFilesTests.RestrictedFolderIsForAdminsOnly;
var
  lFolder: string;
  lAccess: string;
begin
  lFolder := TPath.Combine(FDir, 'closed');
  try
    Assert.IsTrue(TFolderSecurity.RestrictToAdmins(lFolder), 'a new folder');
    lAccess := AccessText(lFolder);
    Assert.IsTrue(lAccess.StartsWith('D:P'), 'not inherited: ' + lAccess);
    Assert.AreEqual(2, Integer(Length(lAccess.Split(['(']))) - 1, lAccess);
    Assert.Contains(lAccess, '(A;OICI;FA;;;SY)');
    Assert.Contains(lAccess, '(A;OICI;FA;;;BA)');
    Assert.IsFalse(TFolderSecurity.RestrictToAdmins(lFolder), 'rights of its own stay');
    Assert.AreEqual(lAccess, AccessText(lFolder));
  finally
    ReopenFolder(lFolder);
  end;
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

procedure TFilesTests.FileNameWithoutFolder;
var
  lCurrent: string;
  lLogger: TLogger;
begin
  lCurrent := GetCurrentDir;
  SetCurrentDir(FDir);
  try
    TAtomicFile.WriteText('plain.txt', 'x');
    Assert.AreEqual('x', TAtomicFile.ReadText('plain.txt'));
    lLogger := TLogger.Create('plain.log');
    try
      lLogger.Info('line');
    finally
      lLogger.Free;
    end;
    Assert.IsTrue(FileExists('plain.log'));
  finally
    SetCurrentDir(lCurrent);
  end;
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

procedure TLogTests.OnLineGetsLinesTheFileCannotTake;
var
  lLogger: TLogger;
  lLock: TFileStream;
  lLines: Integer;
begin
  lLines := 0;
  lLogger := TLogger.Create(TPath.Combine(FDir, 'o.log'));
  try
    lLogger.OnLine :=
      procedure(const ALevel: TLogLevel; const ALine: string)
      begin
        Inc(lLines);
        raise EInvalidOperation.Create('a failing listener is ignored');
      end;
    lLock := TFileStream.Create(lLogger.FileName, fmCreate or fmShareExclusive);
    try
      lLogger.Error('cannot be written');
    finally
      lLock.Free;
    end;
  finally
    lLogger.Free;
  end;
  Assert.AreEqual(1, lLines);
end;

procedure TLogTests.WrongFormatIsLoggedAndDoesNotRaise;
var
  lLogger: TLogger;
begin
  lLogger := TLogger.Create(TPath.Combine(FDir, 'w.log'));
  try
    lLogger.Info('count %d', ['text']);
  finally
    lLogger.Free;
  end;
  Assert.Contains(TFile.ReadAllText(TPath.Combine(FDir, 'w.log')), 'count %d [');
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

procedure TLogTests.RingGivesAllLinesAfterARestart;
var
  lRing: TLogRing;
begin
  lRing := TLogRing.Create(5);
  try
    Assert.AreEqual(0, Integer(Length(lRing.Since(500))), 'nothing logged yet');
    lRing.Add(TLogLevel.Info, 'a');
    lRing.Add(TLogLevel.Info, 'b');
    Assert.AreEqual(2, Integer(Length(lRing.Since(500))), 'a number from before the restart');
    Assert.AreEqual(2, Integer(Length(lRing.Since(3))));
    Assert.AreEqual(0, Integer(Length(lRing.Since(2))), 'up to date');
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
    FEndsAtOnce: Boolean;
  protected
    procedure Startup; override;
    procedure Run; override;
    procedure Shutdown; override;
  end;

procedure TTestWorker.Startup;
begin
  if FFailStart then
    raise EInvalidOperation.Create('no config');
end;

procedure TTestWorker.Run;
begin
  if not FEndsAtOnce then
  begin
    inherited Run;
  end;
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

procedure TThreadingTests.WorkerThatIsDoneCountsAsStarted;
var
  lWorker: TTestWorker;
begin
  lWorker := TTestWorker.Create;
  try
    lWorker.FEndsAtOnce := True;
    lWorker.Start;
    lWorker.WaitFor;
    Assert.AreEqual(TWorkerState.Stopped, lWorker.State);
    Assert.IsTrue(lWorker.WaitStartDone(0));
  finally
    lWorker.Free;
  end;
end;

procedure TThreadingTests.MutexWithoutAccessIsAnotherInstance;
const
  cAclRevision = 2;
var
  lName: string;
  lMutex: THandle;
  lInstance: TSingleInstance;
  lAcl: array[0..63] of Byte;
  lDescriptor: TSecurityDescriptor;
  lAttributes: TSecurityAttributes;
begin
  lName := 'mvrCommonTests-' + TGUID.NewGuid.ToString;
  // An empty access list: nobody may open the mutex, like that of an instance with higher rights.
  Assert.IsTrue(InitializeAcl(PACL(@lAcl)^, SizeOf(lAcl), cAclRevision));
  Assert.IsTrue(InitializeSecurityDescriptor(@lDescriptor, SECURITY_DESCRIPTOR_REVISION));
  Assert.IsTrue(SetSecurityDescriptorDacl(@lDescriptor, True, PACL(@lAcl), False));
  lAttributes.nLength := SizeOf(lAttributes);
  lAttributes.lpSecurityDescriptor := @lDescriptor;
  lAttributes.bInheritHandle := False;
  lMutex := CreateMutex(@lAttributes, False, PChar('Local\' + lName + '.SingleInstance'));
  try
    Assert.IsTrue(lMutex <> 0);
    lInstance := TSingleInstance.Create(lName);
    try
      Assert.IsFalse(lInstance.IsFirst);
    finally
      lInstance.Free;
    end;
  finally
    CloseHandle(lMutex);
  end;
  lInstance := TSingleInstance.Create(lName);
  try
    Assert.IsTrue(lInstance.IsFirst);
  finally
    lInstance.Free;
  end;
end;

procedure TThreadingTests.FailedHttpRequestHasAnError;
var
  lClient: THttpsClient;
  lResult: THttpResult;
begin
  // .invalid never resolves (RFC 2606); without a network the request fails as well.
  lClient := THttpsClient.Create('mvrCommonTests');
  try
    lResult := lClient.Get('mvrcommon.invalid', '/');
  finally
    lClient.Free;
  end;
  Assert.IsFalse(lResult.IsOk);
  Assert.AreNotEqual('', lResult.Error);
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
