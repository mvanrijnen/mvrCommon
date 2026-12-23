unit mvr.Win.SingleInstance;

{ One instance per user session: a named mutex in the Local\ namespace, and a way to bring the running instance to
  the front. Windows only.

  Origin: DesktopIconKeeper (the tray app must not run twice) and RDCManagerX (named mutexes for the vault).

  Usage in the dpr, before Application.Initialize:
    lInstance := TSingleInstance.Create('DesktopIconKeeper');
    if not lInstance.IsFirst then begin lInstance.SignalFirst; exit; end;
  The first instance gets TSingleInstance.ActivateMessage (RegisterWindowMessage) broadcast to its top-level
  windows and shows itself in its handler. Free the object when the app ends. }

interface

uses
  Winapi.Windows;

type
  /// <summary>Holds the instance mutex for the life of the object.</summary>
  TSingleInstance = class
  private
    FMutex: THandle;
    FIsFirst: Boolean;
    FActivateMessage: UINT;
  public
    /// <summary>Creates or opens the mutex Local\&lt;AName&gt;.SingleInstance.</summary>
    constructor Create(const AName: string);
    /// <summary>Releases the mutex.</summary>
    destructor Destroy; override;
    /// <summary>Asks the first instance to show itself (broadcasts ActivateMessage).</summary>
    procedure SignalFirst;
    /// <summary>True when no other instance held the mutex.</summary>
    property IsFirst: Boolean read FIsFirst;
    /// <summary>Registered window message the first instance should handle (show and activate itself).</summary>
    property ActivateMessage: UINT read FActivateMessage;
  end;

implementation

uses
  System.SysUtils;

const
  scMutexFormat = 'Local\%s.SingleInstance';
  scMessageFormat = '%s.Activate';

constructor TSingleInstance.Create(const AName: string);
var
  lError: DWORD;
begin
  inherited Create;
  FActivateMessage := RegisterWindowMessage(PChar(Format(scMessageFormat, [AName])));
  FMutex := CreateMutex(nil, False, PChar(Format(scMutexFormat, [AName])));
  lError := GetLastError;
  // Access denied: the mutex exists, but its owner runs with other rights (as administrator). No mutex for any other
  // reason (very unusual): behave as the first instance rather than refusing to start.
  FIsFirst := (lError <> ERROR_ALREADY_EXISTS) and (lError <> ERROR_ACCESS_DENIED);
end;

destructor TSingleInstance.Destroy;
begin
  if FMutex <> 0 then
  begin
    CloseHandle(FMutex);
  end;
  inherited Destroy;
end;

procedure TSingleInstance.SignalFirst;
var
  lRecipients: DWORD;
begin
  // Only top-level windows of this desktop's applications; the first instance filters on the registered message.
  lRecipients := BSM_APPLICATIONS;
  BroadcastSystemMessage(BSF_POSTMESSAGE or BSF_IGNORECURRENTTASK, @lRecipients, FActivateMessage, 0, 0);
end;

end.
