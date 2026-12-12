unit mvr.Win.Autostart;

{ Start with Windows through HKCU\Software\Microsoft\Windows\CurrentVersion\Run (per user, no admin). Windows only.

  Origin: DesktopIconKeeper (IconKeeper.Core.Autostart).

  The value holds the quoted path of the running exe (plus optional arguments). IsEnabled is only True when the
  value points at this exe: a portable copy moved elsewhere shows as "off" and SetEnabled(True) repairs it. }

interface

type
  /// <summary>The Run value of the current user for one app.</summary>
  TAutostart = class
  public
    /// <summary>True when the Run value AValueName exists and starts this exe (with AArguments).</summary>
    class function IsEnabled(const AValueName: string; const AArguments: string = ''): Boolean; static;
    /// <summary>Writes the Run value (this exe + AArguments) or removes it.</summary>
    class procedure SetEnabled(const AValueName: string; const AEnabled: Boolean; const AArguments: string = ''); static;
    /// <summary>The command line that is written: "&lt;exe&gt;" [arguments].</summary>
    class function BuildCommand(const AArguments: string = ''): string; static;
  end;

implementation

uses
  Winapi.Windows,
  System.SysUtils,
  System.Win.Registry,
  mvr.Core.Lang;

const
  scRunKey = 'Software\Microsoft\Windows\CurrentVersion\Run';
  scQuote = '"';
  scSpace = ' ';

resourcestring
  rsRunKeyOpenFailed = 'Kan registersleutel HKCU\%s niet openen.';

class function TAutostart.BuildCommand(const AArguments: string): string;
begin
  Result := scQuote + ParamStr(0) + scQuote;
  if AArguments <> '' then
  begin
    Result := Result + scSpace + AArguments;
  end;
end;

class function TAutostart.IsEnabled(const AValueName, AArguments: string): Boolean;
var
  lRegistry: TRegistry;
begin
  Result := False;
  lRegistry := nil;
  try
    lRegistry := TRegistry.Create(KEY_READ);
    lRegistry.RootKey := HKEY_CURRENT_USER;
    if lRegistry.OpenKeyReadOnly(scRunKey) and lRegistry.ValueExists(AValueName) then
    begin
      Result := SameText(lRegistry.ReadString(AValueName), BuildCommand(AArguments));
    end;
  finally
    FreeAndNil(lRegistry);
  end;
end;

class procedure TAutostart.SetEnabled(const AValueName: string; const AEnabled: Boolean; const AArguments: string);
var
  lRegistry: TRegistry;
begin
  lRegistry := nil;
  try
    lRegistry := TRegistry.Create(KEY_READ or KEY_WRITE);
    lRegistry.RootKey := HKEY_CURRENT_USER;
    if not lRegistry.OpenKey(scRunKey, True) then
      raise ERegistryException.CreateFmt(_(rsRunKeyOpenFailed), [scRunKey]);
    if AEnabled then
    begin
      lRegistry.WriteString(AValueName, BuildCommand(AArguments));
    end
    else
    begin
      if lRegistry.ValueExists(AValueName) then
      begin
        lRegistry.DeleteValue(AValueName);
      end;
    end;
  finally
    FreeAndNil(lRegistry);
  end;
end;

end.
