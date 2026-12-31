unit mvr.Core.Files;

{ File helpers: atomic writes and the standard data folders of an app. Cross-platform (Windows + POSIX).

  Origin: atomic writes in DesktopIconKeeper (TAppFiles), RDCManagerX (RdcmX.Storage, AppSettings, PinnedDll,
  Tailscale), IPTVGateway (ReplaceFileAtomic/RecoverInterruptedSave in IPTV.App.Config) and CoinTrader
  (Trading.Risk, Backtest.Download); data folders in RDCManagerX (APPDATA/LOCALAPPDATA + app name, repeated in six
  units), IPTVGateway (ProgramData for the service) and CoinTrader (DefaultDataDir, seeding a sample config).

  Atomic write: the text goes to <file>.part, is flushed, and replaces the target in one rename (MoveFileEx with
  REPLACE_EXISTING | WRITE_THROUGH on Windows, rename() on POSIX). A reader always sees either the old or the new
  file, never half of one. A .part left by a crash may be incomplete and is never used. Before 2026-12-23 the name was
  <file>.tmp, and some older apps deleted the target before the rename; RecoverInterruptedSave still takes over
  such a .tmp. On POSIX the new file and the .bak get the access rights (mode) of the file they come from, before
  anything is written to them; on Windows it gets those of its folder (see mvr.Win.FolderSecurity for a
  folder with secrets).

  TFileMover is for large files, which TAtomicFile would read into memory. A rename only works within one volume, and in
  Docker every mount is one, even two folders of the same disk. }

interface

uses
  System.SysUtils;

type
  /// <summary>Atomic reads and writes of whole files.</summary>
  TAtomicFile = class
  public
    const
      scTempSuffix = '.tmp';
      scBackupSuffix = '.bak';
    /// <summary>Writes AText as UTF-8 (without BOM) atomically. AKeepBackup: the previous file is kept as &lt;file&gt;.bak.</summary>
    class procedure WriteText(const AFileName, AText: string; const AKeepBackup: Boolean = False); static;
    /// <summary>Writes ABytes atomically. AKeepBackup: the previous file is kept as &lt;file&gt;.bak.</summary>
    class procedure WriteBytes(const AFileName: string; const ABytes: TBytes; const AKeepBackup: Boolean = False); static;
    /// <summary>Reads a UTF-8 text file (with or without BOM).</summary>
    class function ReadText(const AFileName: string): string; static;
    /// <summary>Reads a UTF-8 text file; False (and AText empty) when it does not exist.</summary>
    class function TryReadText(const AFileName: string; out AText: string): Boolean; static;
    /// <summary>Cleans up after a crash during a save. A &lt;file&gt;.part may be incomplete and is deleted. When only
    /// &lt;file&gt;.tmp exists (left by an older version), it becomes the file; next to the file it is deleted.
    /// True when the .tmp was taken over.</summary>
    class function RecoverInterruptedSave(const AFileName: string): Boolean; static;
    /// <summary>Replaces ATarget by ASource in one rename (ASource disappears).</summary>
    class procedure ReplaceFile(const ASource, ATarget: string); static;
  end;

  /// <summary>Called while a large file is copied, from 0 to ATotal bytes. Return False to stop.</summary>
  TCopyProgress = reference to function(const ACopied, ATotal: Int64): Boolean;

  /// <summary>Moves and copies large files, also to another volume. The target only appears when it is complete; until
  /// then there is a &lt;target&gt;.part. Missing folders of the target are created. An existing target is replaced, so check
  /// that first. An error is an EOSError or EStreamError, and leaves the source as it was.</summary>
  TFileMover = class
  public
    const
      scPartSuffix = '.part';
    /// <summary>Copies a file. False when AOnProgress stopped it; there is no target then.</summary>
    class function Copy(const ASource, ATarget: string; const AOnProgress: TCopyProgress = nil): Boolean; static;
    /// <summary>Moves a file: a rename, or else a copy after which the source is deleted. A source that cannot be
    /// deleted then stays, without an error. False when AOnProgress stopped it.</summary>
    class function Move(const ASource, ATarget: string; const AOnProgress: TCopyProgress = nil): Boolean; static;
    /// <summary>Gives the file a second name instead of a copy (a hard link). Both names are the same file: a change to
    /// one shows in the other, and the space is free only when both are gone. False when it cannot be done, for example
    /// on another volume; use Copy then.</summary>
    class function TryLink(const ASource, ATarget: string): Boolean; static;
  end;

  /// <summary>A lock between processes, held through an open file. The system releases it when the process ends, also
  /// after a crash, so a file that is left behind means nothing. On POSIX a process does not lock itself out. On a disk
  /// without locks (some network shares) taking it always succeeds.</summary>
  TFileLock = class
  private
    FHandle: THandle;
    constructor Create(const AHandle: THandle);
  public
    /// <summary>Releases the lock. The file stays.</summary>
    destructor Destroy; override;
    /// <summary>Takes the lock, and creates AFileName when needed. False when another process holds it, or when the file
    /// cannot be opened for writing.</summary>
    class function TryTake(const AFileName: string; out ALock: TFileLock): Boolean; static;
  end;

  /// <summary>Standard folders of an app; every function creates the folder when it does not exist.</summary>
  TAppPaths = class
  public
    /// <summary>Folder of the running exe, with a trailing path delimiter.</summary>
    class function ExeDir: string; static;
    /// <summary>Per-user roaming data: %APPDATA%\AAppName (POSIX: ~/.config/AAppName). Settings, small data.</summary>
    class function RoamingDataDir(const AAppName: string): string; static;
    /// <summary>Per-user local data: %LOCALAPPDATA%\AAppName (POSIX: ~/.local/share/AAppName). Caches, logs, extracted DLLs.</summary>
    class function LocalDataDir(const AAppName: string): string; static;
    /// <summary>Machine-wide data for services: %ProgramData%\AAppName (POSIX: /var/lib/AAppName).
    /// An environment variable AEnvOverride (when given and set) wins, e.g. COINTRADER_DATA. Every local user can read
    /// a new folder in ProgramData; a service with secrets there calls TFolderSecurity.RestrictToAdmins.</summary>
    class function CommonDataDir(const AAppName: string; const AEnvOverride: string = ''): string; static;
    /// <summary>Copies ASample to ATarget once, when ATarget does not exist yet (first run of a service: seed
    /// ProgramData from a sample next to the exe). True when it copied.</summary>
    class function SeedFile(const ASample, ATarget: string): Boolean; static;
  end;

implementation

uses
  {$IFDEF POSIX}
  Posix.SysStat,
  Posix.SysTypes,
  Posix.Stdio, // inline expansion of RenameFile
  Posix.Unistd, // inline expansion of DeleteFile
  {$ENDIF}
  {$IFDEF MSWINDOWS}
  Winapi.Windows,
  {$ENDIF}
  System.Classes,
  System.IOUtils;

const
  scPartSuffix = '.part';
  {$IFDEF MSWINDOWS}
  scEnvRoaming = 'APPDATA';
  scEnvLocal = 'LOCALAPPDATA';
  scEnvProgramData = 'ProgramData';
  scDefaultProgramData = 'C:\ProgramData';
  {$ENDIF}
  {$IFDEF POSIX}
  scPosixConfig = '.config';
  scPosixLocalShare = '.local/share';
  scPosixVarLib = '/var/lib';
  cPosixRightsMask = $0FFF; // the permission bits of st_mode
  cPosixOwnerOnly = S_IRUSR or S_IWUSR;
  cPosixEveryone = S_IRUSR or S_IWUSR or S_IRGRP or S_IWGRP or S_IROTH or S_IWOTH;
  {$ENDIF}

function EnsureDir(const APath: string): string;
begin
  Result := APath;
  ForceDirectories(Result);
end;

// The folder of a file about to be written; a name without a folder needs none (ForceDirectories raises on '').
procedure EnsureFileDir(const AFileName: string);
var
  lDir: string;
begin
  lDir := ExtractFileDir(AFileName);
  if lDir <> '' then
  begin
    ForceDirectories(lDir);
  end;
end;

class procedure TAtomicFile.ReplaceFile(const ASource, ATarget: string);
begin
  {$IFDEF MSWINDOWS}
  // MoveFileEx with REPLACE_EXISTING is an atomic replacement on the same volume.
  if not MoveFileEx(PChar(ASource), PChar(ATarget), MOVEFILE_REPLACE_EXISTING or MOVEFILE_WRITE_THROUGH) then
    RaiseLastOSError;
  {$ELSE}
  // RenameFile is rename() on POSIX, which replaces an existing target atomically.
  if not RenameFile(ASource, ATarget) then
    RaiseLastOSError;
  {$ENDIF}
end;

// Creates (or empties) ANewFile; on POSIX with the access rights of AExisting, when that exists.
function CreateWithRightsOf(const ANewFile, AExisting: string): TFileStream;
{$IFDEF POSIX}
var
  lMarshaller: TMarshaller;
  lStat: _stat;
  lNew: _stat;
  lError: Integer;
{$ENDIF}
begin
  {$IFDEF POSIX}
  if stat(lMarshaller.AsAnsi(AExisting, CP_UTF8).ToPointer, lStat) = 0 then
  begin
    // An old one may be read-only or open in a reader. The rights are set before the content is written: a private file
    // must not be readable in between.
    System.SysUtils.DeleteFile(ANewFile);
    Result := TFileStream.Create(ANewFile, fmCreate or fmShareExclusive, cPosixOwnerOnly);
    try
      if fchmod(Result.Handle, lStat.st_mode and cPosixRightsMask) <> 0 then
      begin
        lError := GetLastError;
        // A disk that keeps no rights (a network share, a Windows disk in WSL) refuses this, but gives every file the
        // same rights.
        if (fstat(Result.Handle, lNew) <> 0) or
          ((lNew.st_mode and cPosixRightsMask) <> (lStat.st_mode and cPosixRightsMask)) then
        begin
          RaiseLastOSError(lError);
        end;
      end;
    except
      Result.Free;
      raise;
    end;
    exit;
  end;
  {$ENDIF}
  Result := TFileStream.Create(ANewFile, fmCreate or fmShareExclusive);
end;

procedure CopyToBackup(const AFileName, ABackup: string);
{$IFDEF POSIX}
var
  lSource: TFileStream;
  lTarget: TFileStream;
{$ENDIF}
begin
  {$IFDEF POSIX}
  // TFile.Copy gives the copy the default rights.
  lTarget := nil;
  lSource := TFileStream.Create(AFileName, fmOpenRead or fmShareDenyWrite);
  try
    lTarget := CreateWithRightsOf(ABackup, AFileName);
    lTarget.CopyFrom(lSource, 0);
  finally
    lTarget.Free;
    lSource.Free;
  end;
  {$ELSE}
  TFile.Copy(AFileName, ABackup, True);
  {$ENDIF}
end;

class procedure TAtomicFile.WriteBytes(const AFileName: string; const ABytes: TBytes; const AKeepBackup: Boolean);
var
  lTempFile: string;
  lStream: TFileStream;
begin
  EnsureFileDir(AFileName);
  lTempFile := AFileName + scPartSuffix;
  try
    lStream := nil;
    try
      lStream := CreateWithRightsOf(lTempFile, AFileName);
      if Length(ABytes) > 0 then
      begin
        lStream.WriteBuffer(ABytes[0], Length(ABytes));
      end;
      {$IFDEF MSWINDOWS}
      FlushFileBuffers(lStream.Handle);
      {$ENDIF}
    finally
      FreeAndNil(lStream);
    end;
    if AKeepBackup and FileExists(AFileName) then
    begin
      CopyToBackup(AFileName, AFileName + scBackupSuffix);
    end;
    ReplaceFile(lTempFile, AFileName);
  except
    // The target is unchanged; a leftover temp file would only confuse the user (and the next
    // RecoverInterruptedSave would drop it anyway).
    System.SysUtils.DeleteFile(lTempFile);
    raise;
  end;
end;

class procedure TAtomicFile.WriteText(const AFileName, AText: string; const AKeepBackup: Boolean);
begin
  WriteBytes(AFileName, TEncoding.UTF8.GetBytes(AText), AKeepBackup);
end;

class function TAtomicFile.ReadText(const AFileName: string): string;
begin
  // TFile.ReadAllText with an explicit encoding still honours (and strips) a BOM.
  Result := TFile.ReadAllText(AFileName, TEncoding.UTF8);
end;

class function TAtomicFile.TryReadText(const AFileName: string; out AText: string): Boolean;
begin
  AText := '';
  Result := FileExists(AFileName);
  if Result then
  begin
    AText := ReadText(AFileName);
  end;
end;

class function TAtomicFile.RecoverInterruptedSave(const AFileName: string): Boolean;
var
  lTempFile: string;
begin
  Result := False;
  // Written by WriteBytes, which never finished: the content may be incomplete.
  System.SysUtils.DeleteFile(AFileName + scPartSuffix);
  lTempFile := AFileName + scTempSuffix;
  if not FileExists(lTempFile) then
    exit;
  if FileExists(AFileName) then
  begin
    // The rename never happened, so the target is the last complete version.
    System.SysUtils.DeleteFile(lTempFile);
    exit;
  end;
  ReplaceFile(lTempFile, AFileName);
  Result := True;
end;

{ TFileMover }

class function TFileMover.Copy(const ASource, ATarget: string; const AOnProgress: TCopyProgress): Boolean;
const
  cBufferBytes = 1024 * 1024;
var
  lSource: TFileStream;
  lTarget: TFileStream;
  lBuffer: TBytes;
  lPart: string;
  lCopied: Int64;
  lTotal: Int64;
  lCount: Integer;
begin
  EnsureFileDir(ATarget);
  lPart := ATarget + scPartSuffix;
  Result := True;
  lTarget := nil;
  lSource := TFileStream.Create(ASource, fmOpenRead or fmShareDenyWrite);
  try
    try
      {$IFDEF POSIX}
      // Everyone, as far as the umask of the process allows: the user decides, not this unit.
      lTarget := TFileStream.Create(lPart, fmCreate or fmShareExclusive, cPosixEveryone);
      {$ELSE}
      lTarget := TFileStream.Create(lPart, fmCreate or fmShareExclusive);
      {$ENDIF}
      SetLength(lBuffer, cBufferBytes);
      lTotal := lSource.Size;
      lCopied := 0;
      while Result and (lCopied < lTotal) do
      begin
        lCount := lSource.Read(lBuffer[0], cBufferBytes);
        if lCount <= 0 then
          raise EReadError.Create(ASource);
        lTarget.WriteBuffer(lBuffer[0], lCount);
        Inc(lCopied, lCount);
        Result := not Assigned(AOnProgress) or AOnProgress(lCopied, lTotal);
      end;
      if Result then
      begin
        // On the disk before the source may go; a network share only now reports that it is full.
        {$IFDEF MSWINDOWS}
        if not FlushFileBuffers(lTarget.Handle) then
          RaiseLastOSError;
        {$ELSE}
        if fsync(lTarget.Handle) <> 0 then
          RaiseLastOSError;
        {$ENDIF}
      end;
    finally
      FreeAndNil(lTarget);
      FreeAndNil(lSource);
    end;
    if Result then
    begin
      TAtomicFile.ReplaceFile(lPart, ATarget);
    end
    else
    begin
      System.SysUtils.DeleteFile(lPart);
    end;
  except
    System.SysUtils.DeleteFile(lPart);
    raise;
  end;
end;

class function TFileMover.Move(const ASource, ATarget: string; const AOnProgress: TCopyProgress): Boolean;
begin
  EnsureFileDir(ATarget);
  // Any failure leads to the copy: whether it was the volume differs per system, and the copy reports a real problem.
  try
    TAtomicFile.ReplaceFile(ASource, ATarget);
    exit(True);
  except
    on EOSError do
      if not FileExists(ASource) then
        raise;
  end;
  Result := Copy(ASource, ATarget, AOnProgress);
  if Result then
  begin
    System.SysUtils.DeleteFile(ASource);
  end;
end;

class function TFileMover.TryLink(const ASource, ATarget: string): Boolean;
var
  lPart: string;
  {$IFDEF POSIX}
  lMarshaller: TMarshaller;
  {$ENDIF}
begin
  EnsureFileDir(ATarget);
  lPart := ATarget + scPartSuffix;
  System.SysUtils.DeleteFile(lPart);
  {$IFDEF MSWINDOWS}
  Result := CreateHardLink(PChar(lPart), PChar(ASource), nil);
  {$ELSE}
  Result := link(lMarshaller.AsAnsi(ASource, CP_UTF8).ToPointer, lMarshaller.AsAnsi(lPart, CP_UTF8).ToPointer) = 0;
  {$ENDIF}
  if not Result then
    exit;
  try
    TAtomicFile.ReplaceFile(lPart, ATarget);
  except
    on EOSError do
      Result := False;
  end;
  // When the target already was this very file, a rename on Linux succeeds without doing anything.
  System.SysUtils.DeleteFile(lPart);
end;

{ TFileLock }

constructor TFileLock.Create(const AHandle: THandle);
begin
  inherited Create;
  FHandle := AHandle;
end;

destructor TFileLock.Destroy;
begin
  FileClose(FHandle);
  inherited;
end;

class function TFileLock.TryTake(const AFileName: string; out ALock: TFileLock): Boolean;
var
  lHandle: THandle;
begin
  ALock := nil;
  if not FileExists(AFileName) then
  begin
    lHandle := FileCreate(AFileName);
    if lHandle = INVALID_HANDLE_VALUE then
      exit(False);
    FileClose(lHandle);
  end;
  lHandle := FileOpen(AFileName, fmOpenReadWrite or fmShareExclusive);
  Result := lHandle <> INVALID_HANDLE_VALUE;
  if Result then
  begin
    ALock := TFileLock.Create(lHandle);
  end;
end;

class function TAppPaths.ExeDir: string;
begin
  Result := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0)));
end;

class function TAppPaths.RoamingDataDir(const AAppName: string): string;
begin
  {$IFDEF MSWINDOWS}
  Result := EnsureDir(TPath.Combine(GetEnvironmentVariable(scEnvRoaming), AAppName));
  {$ELSE}
  Result := EnsureDir(TPath.Combine(TPath.Combine(TPath.GetHomePath, scPosixConfig), AAppName));
  {$ENDIF}
end;

class function TAppPaths.LocalDataDir(const AAppName: string): string;
begin
  {$IFDEF MSWINDOWS}
  Result := EnsureDir(TPath.Combine(GetEnvironmentVariable(scEnvLocal), AAppName));
  {$ELSE}
  Result := EnsureDir(TPath.Combine(TPath.Combine(TPath.GetHomePath, scPosixLocalShare), AAppName));
  {$ENDIF}
end;

class function TAppPaths.CommonDataDir(const AAppName, AEnvOverride: string): string;
var
  lBase: string;
begin
  if (AEnvOverride <> '') and (GetEnvironmentVariable(AEnvOverride) <> '') then
    exit(EnsureDir(GetEnvironmentVariable(AEnvOverride)));
  {$IFDEF MSWINDOWS}
  lBase := GetEnvironmentVariable(scEnvProgramData);
  if lBase = '' then
  begin
    lBase := scDefaultProgramData;
  end;
  {$ELSE}
  lBase := scPosixVarLib;
  {$ENDIF}
  Result := EnsureDir(TPath.Combine(lBase, AAppName));
end;

class function TAppPaths.SeedFile(const ASample, ATarget: string): Boolean;
begin
  Result := not FileExists(ATarget) and FileExists(ASample);
  if Result then
  begin
    EnsureFileDir(ATarget);
    TFile.Copy(ASample, ATarget, False);
  end;
end;

end.
