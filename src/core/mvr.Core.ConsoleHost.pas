unit mvr.Core.ConsoleHost;

{ Console daemon host for a TWorkerRunner (mvr.Core.Worker): the host does no work itself, it starts the worker
  and stops it cleanly. Cross-platform:
  - Windows: Ctrl+C, closing the window, logoff and shutdown;
  - POSIX: SIGTERM (systemd, docker stop) and SIGINT (Ctrl+C).

  Origin: CoinTrader (host_console\CoinTraderConsole.dpr) and IPTVGateway (host_service\IPTVPlayService.dpr).

  - Exit code 1 when the worker failed to start or stopped after an error, so a supervisor (Task Scheduler, nssm,
    systemd, a Docker restart policy) can restart it.
  - A program that does slow work before Run calls InstallStopHandler first: as PID 1 in a container it has no default
    signal action, so an earlier SIGTERM would be ignored. Run acts on a stop that was requested before it.
  - Windows: QuickEdit is switched off: a click in the window would otherwise freeze every console write until the
    selection is cleared.
  - Console output goes through a queue to its own writer thread, so threads that log never wait for the console.
    When the queue is full a line is dropped on the console only (the log file still has it).
  - Windows: on close/logoff/shutdown Windows ends the process as soon as the handler returns (and after ~5 s anyway);
    the handler waits that long for a clean stop.

  Usage (the whole dpr body):
    ExitCode := TConsoleHost.Run(TMyRunner.Create, 'MyApp 1.2.3 - Ctrl+C to stop'); }

interface

uses
  mvr.Core.Worker;

type
  /// <summary>Console host helpers; one host per process.</summary>
  TConsoleHost = class
  public
    const
      cExitCodeOk = 0;
      cExitCodeFailed = 1;
    /// <summary>Runs AWorker until it stops by itself or a stop is requested; frees it. Returns the exit code.</summary>
    class function Run(const AWorker: TWorkerRunner; const ABanner: string = ''): Integer; static;
    /// <summary>Writes a line through the console queue (thread-safe, never blocks). Usable as a TLogger.OnLine target.</summary>
    class procedure WriteLine(const AText: string); static;
    /// <summary>Catches the stop signals from now on; see the unit header. Run calls it too; calling it again does
    /// nothing.</summary>
    class procedure InstallStopHandler; static;
    /// <summary>Switches QuickEdit off for this console; does nothing on POSIX.</summary>
    class procedure DisableQuickEdit; static;
    /// <summary>True once a stop signal was received.</summary>
    class function IsStopRequested: Boolean; static;
  end;

implementation

uses
  {$IFDEF MSWINDOWS}
  Winapi.Windows,
  {$ENDIF}
  {$IFDEF POSIX}
  Posix.Signal,
  {$ENDIF}
  System.Classes,
  System.Generics.Collections,
  System.SyncObjs,
  System.SysUtils,
  mvr.Core.Lang,
  mvr.Core.Time;

resourcestring
  rsStoppedAfterError = 'Gestopt na een fout: %s';
  rsStopped = 'Gestopt.';

const
  cStopPollMs = 200;
  cQueueDepth = 10000;
  cPushTimeoutMs = 0;
  cDrainMs = 2000;
  cDrainSliceMs = 10;
  scTimeFormat = 'hh:nn:ss';
  scLineFormat = '%s  %s';
  {$IFDEF MSWINDOWS}
  cCtrlCloseWaitMs = 5000;
  cQuickEditMode = $0040;
  cExtendedFlags = $0080;
  {$ENDIF}

var
  // Process-wide state of the host: the signal handler is a plain function.
  GStopRequested: Integer = 0;
  GIsHandlerInstalled: Boolean = False;
  {$IFDEF MSWINDOWS}
  // Never freed: a handler thread may still wait on it while the process ends.
  GStopDone: TEvent;
  {$ENDIF}
  GQueue: TThreadedQueue<string>;
  GWriter: TThread;

{$IFDEF MSWINDOWS}
function ConsoleCtrlHandler(ACtrlType: DWORD): BOOL; stdcall;
begin
  // Never touch the worker here: the main thread owns it and polls this flag.
  AtomicExchange(GStopRequested, 1);
  if (ACtrlType = CTRL_CLOSE_EVENT) or (ACtrlType = CTRL_LOGOFF_EVENT) or (ACtrlType = CTRL_SHUTDOWN_EVENT) then
  begin
    GStopDone.WaitFor(cCtrlCloseWaitMs);
  end;
  Result := True;
end;
{$ENDIF}

{$IFDEF POSIX}
procedure StopSignalHandler(ASigNum: Integer); cdecl;
begin
  // Only async-signal-safe work here: a plain store, no locks, no memory manager. The main loop polls the flag.
  AtomicExchange(GStopRequested, 1);
end;
{$ENDIF}

procedure StartWriter;
begin
  GQueue := TThreadedQueue<string>.Create(cQueueDepth, cPushTimeoutMs, INFINITE);
  GWriter := TThread.CreateAnonymousThread(
    procedure
    var
      lLine: string;
    begin
      while GQueue.PopItem(lLine) = wrSignaled do
      begin
        // After DoShutDown an empty queue still gives wrSignaled, with an empty item; a queued line is never empty.
        if GQueue.ShutDown and (lLine = '') then
        begin
          break;
        end;
        Writeln(lLine);
        Flush(Output);
      end;
    end);
  GWriter.FreeOnTerminate := False;
  GWriter.Start;
end;

procedure StopWriter;
var
  lUntil: UInt64;
begin
  // Write what is left, but only briefly: a blocked console (Ctrl+S) must not hold up the stop. The thread then
  // stays and ends with the process.
  lUntil := MonotonicMs + cDrainMs;
  while (GQueue.QueueSize > 0) and (MonotonicMs < lUntil) do
  begin
    Sleep(cDrainSliceMs);
  end;
  GQueue.DoShutDown;
  lUntil := MonotonicMs + cDrainMs;
  while not GWriter.Finished and (MonotonicMs < lUntil) do
  begin
    Sleep(cDrainSliceMs);
  end;
  if GWriter.Finished then
  begin
    FreeAndNil(GWriter);
  end;
end;

class procedure TConsoleHost.InstallStopHandler;
begin
  if GIsHandlerInstalled then
  begin
    exit;
  end;
  GIsHandlerInstalled := True;
  {$IFDEF MSWINDOWS}
  GStopDone := TEvent.Create(nil, True, False, '');
  SetConsoleCtrlHandler(@ConsoleCtrlHandler, True);
  {$ENDIF}
  {$IFDEF POSIX}
  signal(SIGTERM, @StopSignalHandler);
  signal(SIGINT, @StopSignalHandler);
  {$ENDIF}
end;

class procedure TConsoleHost.DisableQuickEdit;
{$IFDEF MSWINDOWS}
var
  lInput: THandle;
  lMode: DWORD;
begin
  lInput := GetStdHandle(STD_INPUT_HANDLE);
  if (lInput <> INVALID_HANDLE_VALUE) and GetConsoleMode(lInput, lMode) then
  begin
    SetConsoleMode(lInput, (lMode or cExtendedFlags) and not cQuickEditMode);
  end;
end;
{$ELSE}
begin
  // A POSIX terminal has no QuickEdit.
end;
{$ENDIF}

class procedure TConsoleHost.WriteLine(const AText: string);
begin
  if GQueue = nil then
  begin
    Writeln(AText);
    exit;
  end;
  GQueue.PushItem(Format(scLineFormat, [FormatDateTime(scTimeFormat, Now), AText]));
end;

class function TConsoleHost.IsStopRequested: Boolean;
begin
  Result := AtomicCmpExchange(GStopRequested, 1, 1) = 1;
end;

class function TConsoleHost.Run(const AWorker: TWorkerRunner; const ABanner: string): Integer;
begin
  Result := cExitCodeOk;
  InstallStopHandler;
  DisableQuickEdit;
  StartWriter;
  try
    if ABanner <> '' then
    begin
      WriteLine(ABanner);
    end;
    try
      AWorker.Start;
      // Until the worker stops by itself (failed start, fatal error) or a stop is requested.
      while not AWorker.Finished do
      begin
        if IsStopRequested then
        begin
          AWorker.SignalStop;
        end;
        Sleep(cStopPollMs);
      end;
      AWorker.WaitFor;
      if AWorker.State = TWorkerState.Failed then
      begin
        WriteLine(Format(_(rsStoppedAfterError), [AWorker.LastError]));
        Result := cExitCodeFailed;
      end
      else
      begin
        WriteLine(_(rsStopped));
      end;
    finally
      AWorker.Free;
    end;
  finally
    {$IFDEF MSWINDOWS}
    GStopDone.SetEvent;
    {$ENDIF}
    StopWriter;
  end;
end;

end.
