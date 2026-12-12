unit mvr.Win.DllSearch;

{ DLL planting protection. Must be the FIRST unit in the dpr uses clause: its initialization then runs before any
  other unit (VCL, ComObj, ...) can load a DLL by name. Windows only.

  Origin: RDCManagerX (RdcmX.DllSearch).

  SetDefaultDllDirectories(LOAD_LIBRARY_SEARCH_SYSTEM32) makes every later LoadLibrary by plain name (including
  Delphi's "delayed" imports) look only in System32, not in the exe folder (Downloads, a share) or the PATH. DLLs
  loaded by full path (mvr.Win.PinnedDll) and registered COM in-process servers are not affected.

  Limits: static imports in the exe's import table are resolved by the loader before any code runs. Declare your
  own imports of non-KnownDLLs "delayed" (with the SYMBOL_PLATFORM warning switched off); the KnownDLLs (kernel32, user32,
  advapi32, ...) always come from System32. Static imports of the RTL/VCL (version.dll, winspool.drv,
  wtsapi32.dll) cannot be delayed and still follow the standard search order; therefore an app should warn when it
  runs from the Downloads folder (TShellHelper.IsRunningFromDownloads in mvr.Win.Shell). }

interface

/// <summary>True when the search path was restricted (Windows 8 and later; Windows 7 with KB2533623).</summary>
function IsDllSearchRestricted: Boolean;

implementation

uses
  Winapi.Windows;

const
  cLoadLibrarySearchSystem32 = $00000800;
  scSetDefaultDllDirectories = 'SetDefaultDllDirectories';

type
  TSetDefaultDllDirectories = function(ADirectoryFlags: DWORD): BOOL; stdcall;

var
  GIsRestricted: Boolean;

function IsDllSearchRestricted: Boolean;
begin
  Result := GIsRestricted;
end;

procedure RestrictDllSearchToSystem32;
var
  lSetDefaultDllDirectories: TSetDefaultDllDirectories;
begin
  // Looked up dynamically: a static import of a missing function would stop the exe from starting at all.
  @lSetDefaultDllDirectories := GetProcAddress(GetModuleHandle(kernel32), scSetDefaultDllDirectories);
  if Assigned(lSetDefaultDllDirectories) then
  begin
    GIsRestricted := lSetDefaultDllDirectories(cLoadLibrarySearchSystem32);
  end;
  // Also drop the current directory from the classic search order (for callers that bypass the default dirs).
  SetDllDirectory('');
end;

initialization
  RestrictDllSearchToSystem32;

end.
