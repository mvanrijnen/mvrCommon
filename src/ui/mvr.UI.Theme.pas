unit mvr.UI.Theme;

{ Theme for VCL apps: System (follows Windows "Choose your default app mode"), Light or Dark, through VCL styles.
  Windows + VCL only.

  Origin: RDCManagerX (RdcmX.UI.Theme) and DesktopIconKeeper (IconKeeper.UI.Theme).

  - The styles are the .vsf files in mvrCommon\styles (Windows11 Modern Light / Dark), embedded by the app as
    VCLSTYLE resources in its .rc:
      Windows11ModernLight VCLSTYLE "3thParty\\mvrCommon\\styles\\Windows11ModernLight.vsf"
      Windows11ModernDark  VCLSTYLE "3thParty\\mvrCommon\\styles\\Windows11ModernDark.vsf"
  - TStyleManager.TrySetStyle recreates all windows; a hidden form that registered for notifications (session,
    display) must register again in CreateWnd/DestroyWnd.
  - A style that is not embedded falls back to the plain "Windows" style.
  - Controls that paint themselves (StyleElements = []) can ask IsActiveStyleDark for their own colours. }

interface

type
  {$SCOPEDENUMS ON}
  /// <summary>Theme setting: System follows the Windows app mode.</summary>
  TUiTheme = (System, Light, Dark);
  {$SCOPEDENUMS OFF}

const
  /// <summary>The names as stored in settings files.</summary>
  cUiThemeNames: array[TUiTheme] of string = ('system', 'light', 'dark');

/// <summary>Theme from its settings name; unknown = System.</summary>
function UiThemeFromName(const AName: string): TUiTheme;
/// <summary>Windows "Choose your default app mode" = Dark.</summary>
function SystemUsesDarkTheme: Boolean;
/// <summary>Is ATheme dark (System resolved through Windows)?</summary>
function IsDarkTheme(const ATheme: TUiTheme): Boolean;
/// <summary>Activates the VCL style for ATheme. True when the style changed.</summary>
function ApplyTheme(const ATheme: TUiTheme): Boolean;
/// <summary>Is the active VCL style dark (judged by its window colour)?</summary>
function IsActiveStyleDark: Boolean;
/// <summary>Is an RGB colour dark (perceived brightness below half)?</summary>
function IsDarkColor(const AColor: Cardinal): Boolean;

implementation

uses
  Winapi.Windows,
  System.SysUtils,
  System.Win.Registry,
  Vcl.Graphics,
  Vcl.Styles, // registers the style engine and loads the embedded VCLSTYLE resources
  Vcl.Themes;

const
  scDarkStyle = 'Windows11 Modern Dark';
  scLightStyle = 'Windows11 Modern Light';
  scFallbackStyle = 'Windows';
  scPersonalizeKey = 'Software\Microsoft\Windows\CurrentVersion\Themes\Personalize';
  scAppsUseLightTheme = 'AppsUseLightTheme';
  // ITU-R BT.601 luma weights (per mille) and the threshold of a dark colour.
  cRedWeight = 299;
  cGreenWeight = 587;
  cBlueWeight = 114;
  cWeightTotal = 1000;
  cDarkThreshold = 128;

function UiThemeFromName(const AName: string): TUiTheme;
begin
  for Result := Low(TUiTheme) to High(TUiTheme) do
  begin
    if SameText(cUiThemeNames[Result], AName) then
      exit;
  end;
  Result := TUiTheme.System;
end;

function SystemUsesDarkTheme: Boolean;
var
  lRegistry: TRegistry;
begin
  Result := False;
  lRegistry := nil;
  try
    lRegistry := TRegistry.Create(KEY_READ);
    lRegistry.RootKey := HKEY_CURRENT_USER;
    if lRegistry.OpenKeyReadOnly(scPersonalizeKey) and lRegistry.ValueExists(scAppsUseLightTheme) then
    begin
      Result := lRegistry.ReadInteger(scAppsUseLightTheme) = 0;
    end;
  finally
    FreeAndNil(lRegistry);
  end;
end;

function IsDarkTheme(const ATheme: TUiTheme): Boolean;
begin
  case ATheme of
    TUiTheme.Dark:
      begin
        Result := True;
      end;
    TUiTheme.Light:
      begin
        Result := False;
      end;
  else
    Result := SystemUsesDarkTheme;
  end;
end;

function AvailableStyle(const AName: string): string;
var
  lAvailable: string;
begin
  for lAvailable in TStyleManager.StyleNames do
  begin
    if SameText(lAvailable, AName) then
      exit(lAvailable);
  end;
  Result := scFallbackStyle;
end;

function ApplyTheme(const ATheme: TUiTheme): Boolean;
var
  lStyleName: string;
begin
  if IsDarkTheme(ATheme) then
  begin
    lStyleName := AvailableStyle(scDarkStyle);
  end
  else
  begin
    lStyleName := AvailableStyle(scLightStyle);
  end;
  Result := not SameText(TStyleManager.ActiveStyle.Name, lStyleName);
  if Result then
  begin
    Result := TStyleManager.TrySetStyle(lStyleName, False);
  end;
end;

function IsDarkColor(const AColor: Cardinal): Boolean;
begin
  Result := (GetRValue(AColor) * cRedWeight + GetGValue(AColor) * cGreenWeight + GetBValue(AColor) * cBlueWeight)
    div cWeightTotal < cDarkThreshold;
end;

function IsActiveStyleDark: Boolean;
begin
  Result := IsDarkColor(ColorToRGB(TStyleManager.ActiveStyle.GetSystemColor(clWindow)));
end;

end.
