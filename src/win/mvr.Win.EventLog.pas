unit mvr.Win.EventLog;

{ Writes to the Windows Application event log, for services and daemons outside TService (a console host, a worker
  that wants its start/stop and fatal errors visible in Event Viewer). Windows only.

  Origin: IPTVGateway (TService.LogMessage in Svc.IPTVService for start, stop and fatal errors).

  The source does not need to be registered: without registration Event Viewer shows the text with a note that
  the message description is missing. Hook it to TLogger.OnLine for warnings and errors only; the event log is
  not a debug log. }

interface

uses
  mvr.Core.Log;

type
  /// <summary>Event log writer for one source name.</summary>
  TEventLogWriter = class
  private
    FHandle: THandle;
  public
    /// <summary>Opens the event source ASource (the app name).</summary>
    constructor Create(const ASource: string);
    /// <summary>Closes the source.</summary>
    destructor Destroy; override;
    /// <summary>Writes AText with the event type that matches ALevel (Debug and Info: information).</summary>
    procedure Write(const ALevel: TLogLevel; const AText: string);
  end;

implementation

uses
  Winapi.Windows,
  System.SysUtils;

const
  cEventId = 0;
  cCategory = 0;

constructor TEventLogWriter.Create(const ASource: string);
begin
  inherited Create;
  FHandle := RegisterEventSource(nil, PChar(ASource));
end;

destructor TEventLogWriter.Destroy;
begin
  if FHandle <> 0 then
  begin
    DeregisterEventSource(FHandle);
  end;
  inherited Destroy;
end;

procedure TEventLogWriter.Write(const ALevel: TLogLevel; const AText: string);
var
  lType: Word;
  lText: PChar;
begin
  if FHandle = 0 then
    exit;
  case ALevel of
    TLogLevel.Warning:
      begin
        lType := EVENTLOG_WARNING_TYPE;
      end;
    TLogLevel.Error:
      begin
        lType := EVENTLOG_ERROR_TYPE;
      end;
  else
    lType := EVENTLOG_INFORMATION_TYPE;
  end;
  lText := PChar(AText);
  ReportEvent(FHandle, lType, cCategory, cEventId, nil, 1, 0, @lText, nil);
end;

end.
