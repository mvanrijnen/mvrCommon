unit mvr.Win.StackTrace;

{ Call stacks for exceptions, as module+offset, for a log. Windows only.

  Origin: RDCManagerX (RdcmX.Log).

  - TStackTrace.Install hooks Exception.GetExceptionStackInfoProc: when an exception is raised (access violations
    included) RtlCaptureStackBackTrace records up to 48 return addresses while the faulting frames are still on the
    stack, so E.StackTrace holds them as text. It costs a little on every raise: install it when a log is switched
    on. It is idempotent and never removed: removing it while exceptions are in flight would hand their stack
    info to the wrong cleanup. Another hook that is installed already (a debugging library) is left alone.
  - Addresses are written as <module>+$<offset> (AddressText): ASLR loads a module at a different base every run,
    the offset is stable. Look it up in the .map file of the same build (detailed map, Release).
  - ExceptionText builds one log line with context, class, message, address and the stack (when installed).
  - Never put secrets in exception messages: they end up in the log as they are. }

interface

uses
  System.SysUtils;

type
  /// <summary>Exception call stacks and module-relative addresses.</summary>
  TStackTrace = class abstract
  public
    /// <summary>Hooks the RTL so that every exception raised from now on carries its call stack (E.StackTrace).
    /// Idempotent; stays installed.</summary>
    class procedure Install; static;
    /// <summary>True when this unit's hook is the active one.</summary>
    class function IsInstalled: Boolean; static;
    /// <summary>AAddress as module+$offset (e.g. MyApp.exe+$1A2B3C); $address when no module contains it.</summary>
    class function AddressText(const AAddress: Pointer): string; static;
    /// <summary>"context: class: message, address module+$offset" plus, when captured, a line "Stack:" and one
    /// indented line per frame. Call it inside the except block: the address is ExceptAddr.</summary>
    class function ExceptionText(const AContext: string; const AException: Exception): string; static;
  end;

implementation

uses
  Winapi.Windows;

const
  cMaxFrames = 48;
  cGetModuleHandleExFlagUnchangedRefcount = $00000002;
  cGetModuleHandleExFlagFromAddress = $00000004;
  scAddressFormat = '%s+$%x';
  scRawAddressFormat = '$%p';
  scFrameIndent = '    ';
  scExceptionFormat = '%s: %s: %s, address %s';
  scStackHeader = 'Stack:';

type
  TStackInfo = record
    Count: Integer;
    Frames: array[0..cMaxFrames - 1] of Pointer;
  end;
  PStackInfo = ^TStackInfo;

function CaptureStackBackTrace(AFramesToSkip, AFramesToCapture: DWORD; ABackTrace: Pointer; ABackTraceHash: PDWORD): Word; stdcall; external kernel32 name 'RtlCaptureStackBackTrace';
function GetModuleHandleExW(AFlags: DWORD; AModuleName: Pointer; out AModule: HMODULE): BOOL; stdcall; external kernel32 name 'GetModuleHandleExW';

function CaptureStackInfo(ARecord: System.PExceptionRecord): Pointer;
var
  lInfo: PStackInfo;
begin
  New(lInfo);
  // Skip this function itself.
  lInfo.Count := CaptureStackBackTrace(1, cMaxFrames, @lInfo.Frames[0], nil);
  Result := lInfo;
end;

function StackInfoText(AInfo: Pointer): string;
var
  lInfo: PStackInfo;
  lIndex: Integer;
begin
  Result := '';
  lInfo := AInfo;
  if lInfo = nil then
  begin
    exit;
  end;
  for lIndex := 0 to lInfo.Count - 1 do
  begin
    Result := Result + scFrameIndent + TStackTrace.AddressText(lInfo.Frames[lIndex]) + sLineBreak;
  end;
end;

procedure FreeStackInfo(AInfo: Pointer);
begin
  Dispose(PStackInfo(AInfo));
end;

{ TStackTrace }

class procedure TStackTrace.Install;
begin
  if Assigned(Exception.GetExceptionStackInfoProc) then
  begin
    exit;
  end;
  Exception.GetExceptionStackInfoProc := CaptureStackInfo;
  Exception.GetStackInfoStringProc := StackInfoText;
  Exception.CleanUpStackInfoProc := FreeStackInfo;
end;

class function TStackTrace.IsInstalled: Boolean;
begin
  Result := @Exception.GetExceptionStackInfoProc = @CaptureStackInfo;
end;

class function TStackTrace.AddressText(const AAddress: Pointer): string;
var
  lModule: HMODULE;
  lName: array[0..MAX_PATH] of Char;
begin
  if GetModuleHandleExW(cGetModuleHandleExFlagFromAddress or cGetModuleHandleExFlagUnchangedRefcount, AAddress, lModule) and (GetModuleFileName(lModule, lName, Length(lName)) > 0) then
  begin
    Result := Format(scAddressFormat, [ExtractFileName(lName), NativeUInt(AAddress) - NativeUInt(lModule)]);
  end
  else
  begin
    Result := Format(scRawAddressFormat, [AAddress]);
  end;
end;

class function TStackTrace.ExceptionText(const AContext: string; const AException: Exception): string;
var
  lStack: string;
begin
  if AException = nil then
  begin
    Result := AContext;
    exit;
  end;
  Result := Format(scExceptionFormat, [AContext, AException.ClassName, AException.Message, AddressText(ExceptAddr)]);
  lStack := AException.StackTrace.TrimRight;
  if lStack <> '' then
  begin
    Result := Result + sLineBreak + scStackHeader + sLineBreak + lStack;
  end;
end;

end.
