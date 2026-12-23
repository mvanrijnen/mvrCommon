unit mvr.Win.FolderSecurity;

{ Access rights of a data folder. Windows only.

  Origin: IPTVGateway (RestrictDataFolder in Svc.IPTVService).

  A new folder in ProgramData can be read by every local user, who can also create files in it. A service that keeps
  passwords or tokens there closes its folder at every start, before it writes anything:
    TFolderSecurity.RestrictToAdmins(TAppPaths.CommonDataDir('MyApp'));

  - Run it as SYSTEM or as administrator. Afterwards a program without those rights cannot open the folder any more,
    also not a console version of the same app.
  - A folder whose rights are no longer inherited is left alone: it was closed before, or the operator chose the rights.
  - The owner of the folder stays the same and can always change the rights. Let the installer or the service create the
    folder, not a normal user. }

interface

type
  /// <summary>Access rights of folders.</summary>
  TFolderSecurity = class
  public
    /// <summary>Gives only SYSTEM and Administrators access to AFolder and everything in it (full control). Creates the
    /// folder when it does not exist. False when it already had rights of its own, which stay. Raises EOSError when it
    /// fails.</summary>
    class function RestrictToAdmins(const AFolder: string): Boolean; static;
  end;

implementation

uses
  Winapi.AccCtrl,
  Winapi.AclAPI,
  Winapi.Windows,
  System.SysUtils;

{$WARN SYMBOL_PLATFORM OFF}

const
  // Protected (not inherited); full control for SYSTEM and Administrators, inherited by files and folders in it.
  scAdminsOnlySddl = 'D:P(A;OICI;FA;;;SY)(A;OICI;FA;;;BA)';
  cSddlRevision1 = 1;
  cProtectedDacl = DWORD($80000000); // PROTECTED_DACL_SECURITY_INFORMATION
  cSeDaclProtected = $1000; // SE_DACL_PROTECTED

function ConvertStringSecurityDescriptorToSecurityDescriptorW(AText: PWideChar; ARevision: DWORD;
  var ADescriptor: PSecurityDescriptor; ASize: PDWORD): BOOL; stdcall; external 'advapi32.dll';

class function TFolderSecurity.RestrictToAdmins(const AFolder: string): Boolean;
var
  lCurrent: PSecurityDescriptor;
  lWanted: PSecurityDescriptor;
  lDacl: PACL;
  lControl: SECURITY_DESCRIPTOR_CONTROL;
  lRevision: DWORD;
  lIsPresent: BOOL;
  lIsDefaulted: BOOL;
begin
  if not ForceDirectories(AFolder) then
  begin
    RaiseLastOSError;
  end;
  lCurrent := nil;
  lWanted := nil;
  try
    lDacl := nil;
    CheckOSError(GetNamedSecurityInfo(PChar(AFolder), SE_FILE_OBJECT, DACL_SECURITY_INFORMATION, nil, nil, @lDacl, nil,
      @lCurrent));
    Win32Check(GetSecurityDescriptorControl(lCurrent, lControl, lRevision));
    Result := (lControl and cSeDaclProtected) = 0;
    if Result then
    begin
      Win32Check(ConvertStringSecurityDescriptorToSecurityDescriptorW(scAdminsOnlySddl, cSddlRevision1, lWanted, nil));
      lDacl := nil;
      Win32Check(GetSecurityDescriptorDacl(lWanted, lIsPresent, lDacl, lIsDefaulted));
      CheckOSError(SetNamedSecurityInfo(PChar(AFolder), SE_FILE_OBJECT, DACL_SECURITY_INFORMATION or cProtectedDacl,
        nil, nil, lDacl, nil));
    end;
  finally
    if lCurrent <> nil then
    begin
      LocalFree(HLOCAL(lCurrent));
    end;
    if lWanted <> nil then
    begin
      LocalFree(HLOCAL(lWanted));
    end;
  end;
end;

end.
