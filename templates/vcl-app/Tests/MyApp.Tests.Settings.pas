unit MyApp.Tests.Settings;

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TSettingsTests = class
  public
    [Test]
    procedure RoundTripKeepsValuesAndBadJsonKeepsDefaults;
  end;

implementation

uses
  MyApp.Core.Settings;

procedure TSettingsTests.RoundTripKeepsValuesAndBadJsonKeepsDefaults;
var
  lSource: TAppSettings;
  lTarget: TAppSettings;
begin
  lSource := TAppSettings.Create;
  lTarget := TAppSettings.Create;
  try
    Assert.AreEqual('system', lTarget.Theme);
    Assert.AreEqual('system', lTarget.Language);
    lSource.Theme := 'dark';
    lSource.Language := 'en';
    lTarget.LoadFromJson(lSource.ToJson);
    Assert.AreEqual('dark', lTarget.Theme);
    Assert.AreEqual('en', lTarget.Language);
    lTarget.LoadFromJson('not json');
    Assert.AreEqual('dark', lTarget.Theme, 'invalid JSON must not change the settings');
  finally
    lTarget.Free;
    lSource.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TSettingsTests);

end.
