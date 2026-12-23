unit MyApp.Core.Settings;

// User settings of MyApp: settings.json in %APPDATA%\MyApp. No VCL, so the test project can use it.

interface

const
  cAppName = 'MyApp';

type
  /// <summary>The settings that are applied at startup (theme and UI language). Unknown or missing values keep
  /// their default, so an old or damaged settings.json never stops the app.</summary>
  TAppSettings = class
  private
    FTheme: string;
    FLanguage: string;
  public
    constructor Create;
    /// <summary>Full path of settings.json.</summary>
    class function FileName: string; static;
    /// <summary>Reads settings.json when it exists; otherwise the defaults stay.</summary>
    procedure Load;
    /// <summary>Writes settings.json atomically.</summary>
    procedure Save;
    procedure LoadFromJson(const AJson: string);
    function ToJson: string;
    /// <summary>system, light or dark (mvr.UI.Theme.UiThemeFromName).</summary>
    property Theme: string read FTheme write FTheme;
    /// <summary>system, en or nl (mvr.Core.Lang.UiLanguageFromName).</summary>
    property Language: string read FLanguage write FLanguage;
  end;

implementation

uses
  System.IOUtils,
  System.JSON,
  System.SysUtils,
  mvr.Core.Files;

constructor TAppSettings.Create;
begin
  inherited Create;
  FTheme := 'system';
  FLanguage := 'system';
end;

class function TAppSettings.FileName: string;
begin
  Result := TPath.Combine(TAppPaths.RoamingDataDir(cAppName), 'settings.json');
end;

procedure TAppSettings.Load;
var
  lText: string;
begin
  TAtomicFile.RecoverInterruptedSave(FileName);
  try
    if TAtomicFile.TryReadText(FileName, lText) then
      LoadFromJson(lText);
  except
    on E: EEncodingError do
    begin
      // Not UTF-8 (damaged, or saved by another editor): the defaults stay.
    end;
  end;
end;

procedure TAppSettings.Save;
begin
  TAtomicFile.WriteText(FileName, ToJson);
end;

procedure TAppSettings.LoadFromJson(const AJson: string);
var
  lValue: TJSONValue;
  lText: string;
begin
  lValue := TJSONObject.ParseJSONValue(AJson);
  try
    if not (lValue is TJSONObject) then
      Exit;
    if TJSONObject(lValue).TryGetValue<string>('theme', lText) and (lText <> '') then
      FTheme := lText;
    if TJSONObject(lValue).TryGetValue<string>('language', lText) and (lText <> '') then
      FLanguage := lText;
  finally
    lValue.Free;
  end;
end;

function TAppSettings.ToJson: string;
var
  lObject: TJSONObject;
begin
  lObject := TJSONObject.Create;
  try
    lObject.AddPair('theme', FTheme);
    lObject.AddPair('language', FLanguage);
    Result := lObject.Format(2);
  finally
    lObject.Free;
  end;
end;

end.
