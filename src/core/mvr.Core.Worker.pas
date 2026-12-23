unit mvr.Core.Worker;

{ Base class for the worker thread of a service or daemon: "one core + thin hosts" (see docs\conventions.md).
  The worker owns the app context for its whole life; a host (Windows service, console daemon, VCL dev form) only
  starts it, signals stop and waits. Cross-platform (RTL only).

  Origin: CoinTrader (TAppRunner in CoinTrader.App.Runner) and IPTVGateway (TAppRunner in IPTV.App.Runner).

  Override:
    Startup   create the context (config, database, server); an exception makes the state Failed
    Run       optional; the default waits until stop is signalled. Long loops check StopRequested or call
              WaitForStop(AMs) instead of Sleep, so a stop is never delayed by a sleep slice.
    Shutdown  free the context; always runs after a successful Startup, also when Run raised.

  Hosts: WaitStartDone(ATimeoutMs) after Start, to report a failed start (exit code 1, SCM error); StopAndWait on
  shutdown. }

interface

uses
  System.Classes,
  System.SyncObjs,
  System.SysUtils;

type
  {$SCOPEDENUMS ON}
  /// <summary>Life cycle of the worker.</summary>
  TWorkerState = (Starting, Running, Failed, Stopping, Stopped);
  {$SCOPEDENUMS OFF}

  /// <summary>Called on the worker thread for every state change (log it; marshal to a UI yourself).</summary>
  TWorkerStateEvent = reference to procedure(const AState: TWorkerState; const AError: string);

  /// <summary>Worker thread that owns the app context. Create, then Start.</summary>
  TWorkerRunner = class(TThread)
  private
    FStopEvent: TEvent;
    FStartDoneEvent: TEvent;
    FDoneEvent: TEvent;
    FState: Integer;
    FIsStartupDone: Boolean;
    FLastError: string;
    FLock: TCriticalSection;
    FOnStateChanged: TWorkerStateEvent;
    procedure SetState(const AState: TWorkerState; const AError: string = '');
    function GetState: TWorkerState;
    function GetLastError: string;
    procedure ExecuteLifeCycle;
  protected
    /// <summary>Creates the app context. Raise to fail the start.</summary>
    procedure Startup; virtual; abstract;
    /// <summary>The work. The default waits until stop is signalled.</summary>
    procedure Run; virtual;
    /// <summary>Frees the app context.</summary>
    procedure Shutdown; virtual; abstract;
    /// <summary>Waits up to AMs or until stop is signalled; True when stop was signalled.</summary>
    function WaitForStop(const AMs: Cardinal): Boolean;
    /// <summary>True once stop was signalled.</summary>
    function StopRequested: Boolean;
    /// <summary>The thread body; do not override, override Startup/Run/Shutdown.</summary>
    procedure Execute; override;
    /// <summary>Wakes WaitForStop when Terminate is called.</summary>
    procedure TerminatedSet; override;
  public
    /// <summary>Creates the thread suspended; call Start.</summary>
    constructor Create;
    /// <summary>Stops (if needed) and frees the events.</summary>
    destructor Destroy; override;
    /// <summary>Asks the worker to stop; returns at once.</summary>
    procedure SignalStop;
    /// <summary>Signals stop and waits for the thread to end, at most ATimeoutMs (INFINITE = no limit). True when it ended.</summary>
    function StopAndWait(const ATimeoutMs: Cardinal = INFINITE): Boolean;
    /// <summary>Waits until Startup finished (successfully or not). True when it succeeded
    /// within ATimeoutMs and the worker has not failed since; a worker that is already done counts as
    /// started.</summary>
    function WaitStartDone(const ATimeoutMs: Cardinal): Boolean;
    /// <summary>Current state.</summary>
    property State: TWorkerState read GetState;
    /// <summary>The error of a failed Startup, Run or Shutdown ('' when none).</summary>
    property LastError: string read GetLastError;
    /// <summary>Optional; see TWorkerStateEvent. Set before Start.</summary>
    property OnStateChanged: TWorkerStateEvent read FOnStateChanged write FOnStateChanged;
  end;

implementation

const
  scErrorFormat = '%s: %s';

constructor TWorkerRunner.Create;
begin
  inherited Create(True);
  FreeOnTerminate := False;
  FLock := TCriticalSection.Create;
  FStopEvent := TEvent.Create(nil, True, False, '');
  FStartDoneEvent := TEvent.Create(nil, True, False, '');
  FDoneEvent := TEvent.Create(nil, True, False, '');
  FState := Ord(TWorkerState.Starting);
end;

destructor TWorkerRunner.Destroy;
begin
  if not Finished and not Suspended then
  begin
    StopAndWait;
  end;
  inherited Destroy;
  FreeAndNil(FDoneEvent);
  FreeAndNil(FStartDoneEvent);
  FreeAndNil(FStopEvent);
  FreeAndNil(FLock);
end;

procedure TWorkerRunner.SetState(const AState: TWorkerState; const AError: string);
begin
  FLock.Enter;
  try
    FState := Ord(AState);
    if AError <> '' then
    begin
      FLastError := AError;
    end;
  finally
    FLock.Leave;
  end;
  if Assigned(FOnStateChanged) then
  begin
    try
      FOnStateChanged(AState, AError);
    except
      on E: Exception do
      begin
        // Deliberately ignored: a failing state handler must not kill the worker.
      end;
    end;
  end;
end;

function TWorkerRunner.GetState: TWorkerState;
begin
  FLock.Enter;
  try
    Result := TWorkerState(FState);
  finally
    FLock.Leave;
  end;
end;

function TWorkerRunner.GetLastError: string;
begin
  FLock.Enter;
  try
    Result := FLastError;
  finally
    FLock.Leave;
  end;
end;

procedure TWorkerRunner.Run;
begin
  FStopEvent.WaitFor(INFINITE);
end;

function TWorkerRunner.WaitForStop(const AMs: Cardinal): Boolean;
begin
  Result := FStopEvent.WaitFor(AMs) = wrSignaled;
end;

function TWorkerRunner.StopRequested: Boolean;
begin
  Result := Terminated or (FStopEvent.WaitFor(0) = wrSignaled);
end;

procedure TWorkerRunner.TerminatedSet;
begin
  inherited TerminatedSet;
  FStopEvent.SetEvent;
end;

procedure TWorkerRunner.Execute;
begin
  try
    ExecuteLifeCycle;
  finally
    FStartDoneEvent.SetEvent;
    FDoneEvent.SetEvent;
  end;
end;

procedure TWorkerRunner.ExecuteLifeCycle;
begin
  // Freed without ever being started: TThread.Destroy resumes the thread only to let it end.
  if Terminated then
  begin
    SetState(TWorkerState.Stopped);
    exit;
  end;
  try
    Startup;
  except
    on E: Exception do
    begin
      SetState(TWorkerState.Failed, Format(scErrorFormat, [E.ClassName, E.Message]));
      exit;
    end;
  end;
  SetState(TWorkerState.Running);
  // Written before the event that lets WaitStartDone read it.
  FIsStartupDone := True;
  FStartDoneEvent.SetEvent;
  try
    try
      Run;
    except
      on E: Exception do
      begin
        SetState(TWorkerState.Failed, Format(scErrorFormat, [E.ClassName, E.Message]));
      end;
    end;
  finally
    if GetState <> TWorkerState.Failed then
    begin
      SetState(TWorkerState.Stopping);
    end;
    try
      Shutdown;
    except
      on E: Exception do
      begin
        SetState(TWorkerState.Failed, Format(scErrorFormat, [E.ClassName, E.Message]));
      end;
    end;
    if GetState <> TWorkerState.Failed then
    begin
      SetState(TWorkerState.Stopped);
    end;
  end;
end;

procedure TWorkerRunner.SignalStop;
begin
  FStopEvent.SetEvent;
  Terminate;
end;

function TWorkerRunner.StopAndWait(const ATimeoutMs: Cardinal): Boolean;
begin
  SignalStop;
  if Suspended then
    exit(True);
  if ATimeoutMs = INFINITE then
  begin
    WaitFor;
    Result := True;
  end
  else
  begin
    Result := FDoneEvent.WaitFor(ATimeoutMs) = wrSignaled;
    if Result then
    begin
      // Execute has returned; WaitFor only collects the thread end.
      WaitFor;
    end;
  end;
end;

function TWorkerRunner.WaitStartDone(const ATimeoutMs: Cardinal): Boolean;
begin
  Result := (FStartDoneEvent.WaitFor(ATimeoutMs) = wrSignaled) and FIsStartupDone
    and (GetState <> TWorkerState.Failed);
end;

end.
