unit mvr.Win.ConsoleHost;

{ Console daemon host for a TWorkerRunner (mvr.Core.Worker): the host does no work itself, it starts the worker
  and stops it cleanly on Ctrl+C, closing the window, logoff or shutdown. Windows only.

  Origin: CoinTrader (host_console\CoinTraderConsole.dpr) and IPTVGateway (host_service\IPTVPlayService.dpr).

  - Exit code 1 when the worker failed to start or stopped after an error, so a supervisor (Task Scheduler, nssm)
    can restart it.
  - QuickEdit is switched off: a click in the window would otherwise freeze every console write until the
    selection is cleared.
  - Console output goes through a queue to its own writer thread, so threads that log never wait for the console.
    When the queue is full a line is dropped on the console only (the log file still has it).
  - On close/logoff/shutdown Windows ends the process as soon as the handler returns (and after ~5 s anyway);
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
    /// <summary>Switches QuickEdit off for this console.</summary>
    class procedure DisableQuickEdit; static;
    /// <summary>True once Ctrl+C, close, logoff or shutdown was received.</summary>
    class function IsStopRequested: Boolean; static;
  end;

implementation

uses
  Winapi.Windows,
  System.Classes,
  System.Generics.Collections,
  System.SyncObjs,
  System.SysUtils,
  mvr.Core.Lang;

resourcestring
  rsStoppedAfterError = 'Gestopt na een fout: %s';
  rsStopped = 'Gestopt.';

const
  cStopPollMs = 200;
  cCtrlCloseWaitMs = 5000;
  cQueueDepth = 10000;
  cPushTimeoutMs = 0;
  cDrainMs = 2000;
  cDrainSliceMs = 10;
  cQuickEditMode = $0040;
  cExtendedFlags = $0080;
  scTimeFormat = 'hh:nn:ss';
  scLineFormat = '%s  %s';

var
  // Process-wide state of the host: the control handler is a plain stdcall function.
  GStopRequested: Integer = 0;
  // Never freed: a handler thread may still wait on it while the process ends.
  GStopDone: TEvent;
  GQueue: TThreadedQueue<string>;
  GWriter: TThread;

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
  lUntil := GetTickCount64 + cDrainMs;
  while (GQueue.QueueSize > 0) and (GetTickCount64 < lUntil) do
  begin
    Sleep(cDrainSliceMs);
  end;
  GQueue.DoShutDown;
  if WaitForSingleObject(GWriter.Handle, cDrainMs) = WAIT_OBJECT_0 then
  begin
    FreeAndNil(GWriter);
  end;
end;

class procedure TConsoleHost.DisableQuickEdit;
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
  DisableQuickEdit;
  StartWriter;
  GStopDone := TEvent.Create(nil, True, False, '');
  SetConsoleCtrlHandler(@ConsoleCtrlHandler, True);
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
    GStopDone.SetEvent;
    StopWriter;
  end;
end;

end.
