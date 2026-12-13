program MyApp;

uses
  // First: restricts DLL loading by name to System32 before any other unit initializes (DLL planting).
  mvr.Win.DllSearch,
  Vcl.Forms,
  Vcl.Styles,
  mvr.Core.Lang,
  mvr.UI.Theme,
  MyApp.Core.Settings in 'Source\MyApp.Core.Settings.pas',
  MyApp.UI.Main in 'Source\MyApp.UI.Main.pas' {frmMain};

{$R *.res}
// Version yyyy.mm.dd.xxx: Source\Version.rc is generated on every build by mvrCommon's tools\NextVersion.ps1
// (tools\Version.targets, settings in version.config.json).
{$R 'Version.res' 'Source\Version.rc'}
{$R 'Lang.res' 'Source\Lang.rc'}
{$R 'Styles.res' 'Source\Styles.rc'}

/// <summary>Theme and language from the settings, before the first window: a later style switch recreates every
/// window, and forms translate their DFM texts while loading.</summary>
procedure ApplyStartupSettings;
var
  lSettings: TAppSettings;
begin
  lSettings := TAppSettings.Create;
  try
    lSettings.Load;
    ApplyTheme(UiThemeFromName(lSettings.Theme));
    SetUiLanguage(ResolveLanguageCode(UiLanguageFromName(lSettings.Language)));
  finally
    lSettings.Free;
  end;
end;

begin
  {$IFDEF DEBUG}
  ReportMemoryLeaksOnShutdown := True;
  {$ENDIF}
  Application.Initialize;
  Application.MainFormOnTaskbar := True;
  Application.Title := 'MyApp';
  ApplyStartupSettings;
  Application.CreateForm(TfrmMain, frmMain);
  Application.Run;
end.
