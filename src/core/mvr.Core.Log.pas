unit mvr.Core.Log;

{ Text log with rotation, thread-safe, cross-platform (RTL only).

  Origin: DesktopIconKeeper (IconKeeper.Core.Log), CoinTrader (CoinTrader.Core.Log), RDCManagerX (RdcmX.Log).

  - Every line: timestamp (local or UTC), level, text; UTF-8 without BOM.
  - At MaxSizeBytes (1 MB by default) the file is renamed to <name>.1.log, older ones shift up to
    <name>.<BackupCount>.log; the oldest is dropped. While another program blocks the rename, the file keeps
    growing and the backups stay. <name>.0.log exists only during a rotation.
  - Log failures are ignored: logging must never make an app fail. A format string that does not match its
    arguments is logged as it is, with the error behind it.
  - One lock per logger: safe from any thread. Every line opens and closes the file, so another process (an
    editor, tail) can always read it.
  - OnLine lets a host mirror lines elsewhere (a UI log view through mvr.Core.LogRing, the Windows Event Log). It
    also gets a line that could not be written to the file. }

interface

uses
  System.SyncObjs,
  System.SysUtils;

type
  {$SCOPEDENUMS ON}
  /// <summary>Severity of a log line.</summary>
  TLogLevel = (Debug, Info, Warning, Error);
  {$SCOPEDENUMS OFF}

  /// <summary>Called after every line written (for example to show it in a UI or the Event Log as well).</summary>
  TLogLineEvent = reference to procedure(const ALevel: TLogLevel; const ALine: string);

  /// <summary>Text log with rotation.</summary>
  TLogger = class
  public
    const
      cDefaultMaxSizeBytes = 1024 * 1024;
      cDefaultBackupCount = 1;
  private
    FFileName: string;
    FEnabled: Boolean;
    FMinLevel: TLogLevel;
    FMaxSizeBytes: Int64;
    FBackupCount: Integer;
    FUseUtc: Boolean;
    FOnLine: TLogLineEvent;
    FLock: TCriticalSection;
    function GetBackupName(const AIndex: Integer): string;
    procedure RotateIfNeeded;
    procedure AppendLine(const ALine: string);
  public
    /// <summary>Creates a logger that writes to AFileName; the folder is created with the first line.</summary>
    constructor Create(const AFileName: string);
    /// <summary>Frees the lock.</summary>
    destructor Destroy; override;
    /// <summary>Writes a line with timestamp and level (when Enabled and ALevel &gt;= MinLevel).</summary>
    procedure Log(const ALevel: TLogLevel; const AText: string);
    /// <summary>Debug line (only when MinLevel = Debug).</summary>
    procedure Debug(const AText: string); overload;
    /// <summary>Debug line with Format arguments.</summary>
    procedure Debug(const AFormat: string; const AArgs: array of const); overload;
    /// <summary>Informational line.</summary>
    procedure Info(const AText: string); overload;
    /// <summary>Informational line with Format arguments.</summary>
    procedure Info(const AFormat: string; const AArgs: array of const); overload;
    /// <summary>Warning.</summary>
    procedure Warning(const AText: string); overload;
    /// <summary>Warning with Format arguments.</summary>
    procedure Warning(const AFormat: string; const AArgs: array of const); overload;
    /// <summary>Error.</summary>
    procedure Error(const AText: string); overload;
    /// <summary>Error with Format arguments.</summary>
    procedure Error(const AFormat: string; const AArgs: array of const); overload;
    /// <summary>Error with the message and class of an exception.</summary>
    procedure Exception(const AContext: string; const AException: System.SysUtils.Exception);
    /// <summary>Empties the log file and deletes its rotated backups, under the lock (no line from another thread
    /// in between); False when the file could not be emptied (locked by another program, no access).</summary>
    function Clear: Boolean;
    /// <summary>Full path of the log file.</summary>
    property FileName: string read FFileName;
    /// <summary>Disabled = nothing is written.</summary>
    property Enabled: Boolean read FEnabled write FEnabled;
    /// <summary>Lower levels are skipped (Info by default).</summary>
    property MinLevel: TLogLevel read FMinLevel write FMinLevel;
    /// <summary>Size above which the file is rotated.</summary>
    property MaxSizeBytes: Int64 read FMaxSizeBytes write FMaxSizeBytes;
    /// <summary>Number of old files kept (&lt;name&gt;.1.log ...); at least 1.</summary>
    property BackupCount: Integer read FBackupCount write FBackupCount;
    /// <summary>Timestamps in UTC (services) instead of local time (desktop apps).</summary>
    property UseUtc: Boolean read FUseUtc write FUseUtc;
    /// <summary>Optional: for every line, after the attempt to write it, inside the lock and on the logging
    /// thread.</summary>
    property OnLine: TLogLineEvent read FOnLine write FOnLine;
  end;

implementation

uses
  {$IFDEF POSIX}
  Posix.Stdio, // inline expansion of RenameFile
  Posix.Unistd, // inline expansion of DeleteFile
  {$ENDIF}
  {$IFDEF MSWINDOWS}
  Winapi.Windows, // inline expansion of RenameFile/DeleteFile
  {$ENDIF}
  System.Classes,
  System.Math,
  mvr.Core.Time;

const
  scTimestampFormat = 'yyyy-mm-dd hh:nn:ss.zzz';
  scUtcSuffix = 'Z';
  scLineFormat = '%s [%s] %s';
  scBackupFormat = '.%d.log';
  cPendingIndex = 0;
  scExceptionFormat = '%s: %s (%s)';
  scLevelNames: array[TLogLevel] of string = ('DEBUG', 'INFO ', 'WARN ', 'ERROR');

// Format that never raises: a wrong format string in a log call must not make the app fail.
function FormatText(const AFormat: string; const AArgs: array of const): string;
begin
  try
    Result := Format(AFormat, AArgs);
  except
    on E: Exception do
    begin
      Result := AFormat + ' [' + E.Message + ']';
    end;
  end;
end;

constructor TLogger.Create(const AFileName: string);
begin
  inherited Create;
  FFileName := AFileName;
  FEnabled := True;
  FMinLevel := TLogLevel.Info;
  FMaxSizeBytes := cDefaultMaxSizeBytes;
  FBackupCount := cDefaultBackupCount;
  FLock := TCriticalSection.Create;
end;

destructor TLogger.Destroy;
begin
  FreeAndNil(FLock);
  inherited Destroy;
end;

function TLogger.GetBackupName(const AIndex: Integer): string;
begin
  Result := ChangeFileExt(FFileName, Format(scBackupFormat, [AIndex]));
end;

procedure TLogger.RotateIfNeeded;
var
  lSearch: TSearchRec;
  lSize: Int64;
  lPending: string;
  i: Integer;
begin
  if FindFirst(FFileName, faAnyFile, lSearch) <> 0 then
    exit;
  try
    lSize := lSearch.Size;
  finally
    System.SysUtils.FindClose(lSearch);
  end;
  if lSize < FMaxSizeBytes then
    exit;
  // The active file moves first: when another program holds it open this fails, and no backup may be lost then.
  // A pending file that is there already is from an interrupted rotation: finish that one.
  lPending := GetBackupName(cPendingIndex);
  if not FileExists(lPending) and not RenameFile(FFileName, lPending) then
  begin
    exit;
  end;
  System.SysUtils.DeleteFile(GetBackupName(Max(FBackupCount, 1)));
  for i := Max(FBackupCount, 1) - 1 downto 1 do
  begin
    RenameFile(GetBackupName(i), GetBackupName(i + 1));
  end;
  RenameFile(lPending, GetBackupName(1));
end;

procedure TLogger.AppendLine(const ALine: string);
var
  lStream: TFileStream;
  lBytes: TBytes;
  lDir: string;
begin
  lBytes := TEncoding.UTF8.GetBytes(ALine + sLineBreak);
  lStream := nil;
  try
    if FileExists(FFileName) then
    begin
      lStream := TFileStream.Create(FFileName, fmOpenWrite or fmShareDenyWrite);
    end
    else
    begin
      // A name without a folder is a file in the current one; ForceDirectories raises on ''.
      lDir := ExtractFileDir(FFileName);
      if lDir <> '' then
      begin
        ForceDirectories(lDir);
      end;
      lStream := TFileStream.Create(FFileName, fmCreate or fmShareDenyWrite);
    end;
    lStream.Seek(0, soEnd);
    lStream.WriteBuffer(lBytes, Length(lBytes));
  finally
    FreeAndNil(lStream);
  end;
end;

procedure TLogger.Log(const ALevel: TLogLevel; const AText: string);
var
  lTime: string;
  lLine: string;
begin
  if not FEnabled or (ALevel < FMinLevel) then
    exit;
  if FUseUtc then
  begin
    lTime := FormatDateTime(scTimestampFormat, NowUtc) + scUtcSuffix;
  end
  else
  begin
    lTime := FormatDateTime(scTimestampFormat, Now);
  end;
  lLine := Format(scLineFormat, [lTime, scLevelNames[ALevel], AText]);
  FLock.Enter;
  try
    try
      RotateIfNeeded;
      AppendLine(lLine);
    except
      on E: System.SysUtils.Exception do
      begin
        // Deliberately ignored: a full or locked log file must not stop the app.
      end;
    end;
    if Assigned(FOnLine) then
    begin
      try
        FOnLine(ALevel, lLine);
      except
        on E: System.SysUtils.Exception do
        begin
          // Deliberately ignored: a failing listener must not stop the app either.
        end;
      end;
    end;
  finally
    FLock.Leave;
  end;
end;

procedure TLogger.Debug(const AText: string);
begin
  Log(TLogLevel.Debug, AText);
end;

procedure TLogger.Debug(const AFormat: string; const AArgs: array of const);
begin
  Log(TLogLevel.Debug, FormatText(AFormat, AArgs));
end;

procedure TLogger.Info(const AText: string);
begin
  Log(TLogLevel.Info, AText);
end;

procedure TLogger.Info(const AFormat: string; const AArgs: array of const);
begin
  Log(TLogLevel.Info, FormatText(AFormat, AArgs));
end;

procedure TLogger.Warning(const AText: string);
begin
  Log(TLogLevel.Warning, AText);
end;

procedure TLogger.Warning(const AFormat: string; const AArgs: array of const);
begin
  Log(TLogLevel.Warning, FormatText(AFormat, AArgs));
end;

procedure TLogger.Error(const AText: string);
begin
  Log(TLogLevel.Error, AText);
end;

procedure TLogger.Error(const AFormat: string; const AArgs: array of const);
begin
  Log(TLogLevel.Error, FormatText(AFormat, AArgs));
end;

function TLogger.Clear: Boolean;
var
  lStream: TFileStream;
  i: Integer;
begin
  Result := True;
  FLock.Enter;
  try
    try
      if FileExists(FFileName) then
      begin
        lStream := TFileStream.Create(FFileName, fmOpenWrite or fmShareDenyWrite);
        try
          lStream.Size := 0;
        finally
          lStream.Free;
        end;
      end;
      for i := cPendingIndex to Max(FBackupCount, 1) do
      begin
        System.SysUtils.DeleteFile(GetBackupName(i));
      end;
    except
      Result := False;
    end;
  finally
    FLock.Leave;
  end;
end;

procedure TLogger.Exception(const AContext: string; const AException: System.SysUtils.Exception);
begin
  if AException = nil then
  begin
    Log(TLogLevel.Error, AContext);
  end
  else
  begin
    Log(TLogLevel.Error, Format(scExceptionFormat, [AContext, AException.Message, AException.ClassName]));
  end;
end;

end.
