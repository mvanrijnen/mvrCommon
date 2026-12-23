unit mvr.Core.Files;

{ File helpers: atomic writes and the standard data folders of an app. Cross-platform (Windows + POSIX).

  Origin: atomic writes in DesktopIconKeeper (TAppFiles), RDCManagerX (RdcmX.Storage, AppSettings, PinnedDll,
  Tailscale), IPTVGateway (ReplaceFileAtomic/RecoverInterruptedSave in IPTV.App.Config) and CoinTrader
  (Trading.Risk, Backtest.Download); data folders in RDCManagerX (APPDATA/LOCALAPPDATA + app name, repeated in six
  units), IPTVGateway (ProgramData for the service) and CoinTrader (DefaultDataDir, seeding a sample config).

  Atomic write: the text goes to <file>.tmp, is flushed, and replaces the target in one rename (MoveFileEx with
  REPLACE_EXISTING | WRITE_THROUGH on Windows, rename() on POSIX). A reader always sees either the old or the new
  file, never half of one. RecoverInterruptedSave picks up a .tmp left by a crash between write and rename. }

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
    /// <summary>When only &lt;file&gt;.tmp exists (a crash after the write, before the rename), makes it the file.
    /// When both exist the .tmp is an unfinished write and is deleted. True when the .tmp was taken over.</summary>
    class function RecoverInterruptedSave(const AFileName: string): Boolean; static;
    /// <summary>Replaces ATarget by ASource in one rename (ASource disappears).</summary>
    class procedure ReplaceFile(const ASource, ATarget: string); static;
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
    /// An environment variable AEnvOverride (when given and set) wins, e.g. COINTRADER_DATA.</summary>
    class function CommonDataDir(const AAppName: string; const AEnvOverride: string = ''): string; static;
    /// <summary>Copies ASample to ATarget once, when ATarget does not exist yet (first run of a service: seed
    /// ProgramData from a sample next to the exe). True when it copied.</summary>
    class function SeedFile(const ASample, ATarget: string): Boolean; static;
  end;

implementation

uses
  {$IFDEF POSIX}
  Posix.Stdio, // inline expansion of RenameFile
  Posix.Unistd, // inline expansion of DeleteFile
  {$ENDIF}
  {$IFDEF MSWINDOWS}
  Winapi.Windows,
  {$ENDIF}
  System.Classes,
  System.IOUtils;

const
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

class procedure TAtomicFile.WriteBytes(const AFileName: string; const ABytes: TBytes; const AKeepBackup: Boolean);
var
  lTempFile: string;
  lStream: TFileStream;
begin
  EnsureFileDir(AFileName);
  lTempFile := AFileName + scTempSuffix;
  try
    lStream := nil;
    try
      lStream := TFileStream.Create(lTempFile, fmCreate or fmShareExclusive);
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
      TFile.Copy(AFileName, AFileName + scBackupSuffix, True);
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
