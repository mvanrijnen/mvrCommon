unit mvr.Tests.Core;

{ Tests of the pure core units: Version, UpdateCheck, Time, Lang (catalogue parsing, designer texts), Backoff. }

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TVersionTests = class
  public
    [Test]
    [TestCase('date', '2026.12.12.002,True')]
    [TestCase('plain3', '1.2.44,True')]
    [TestCase('single', '7,True')]
    [TestCase('empty', ',False')]
    [TestCase('five', '1.2.3.4.5,False')]
    [TestCase('hex', '1.0x7,False')]
    [TestCase('sign', '1.-2,False')]
    [TestCase('blankpart', '1..2,False')]
    [TestCase('toolong', '1.1234567,False')]
    procedure IsVersion(const AVersion: string; const AExpected: Boolean);
    [Test]
    procedure CompareOrdersPartByPart;
    [Test]
    procedure MissingPartsCountAsZero;
    [Test]
    procedure IsNewerTreatsInvalidCurrentAsOlder;
    [Test]
    procedure FromTagStripsV;
  end;

  [TestFixture]
  TUpdateCheckTests = class
  public
    [Test]
    procedure ParsesApiShape;
    [Test]
    procedure ParsesShortManifest;
    [Test]
    procedure ForeignPageBecomesLatest;
    [Test]
    procedure RejectsGarbage;
    [Test]
    procedure BuildVersionJsonRoundTrips;
    [Test]
    procedure AllowedDownloadUrls;
    [Test]
    procedure DownloadUrlHostCannotBeFaked;
    [Test]
    procedure IsDue;
  end;

  [TestFixture]
  TTimeTests = class
  public
    [Test]
    procedure IsoRoundTrip;
    [Test]
    procedure IsoWithOffsetIsConvertedToUtc;
    [Test]
    procedure UnixMsRoundTrip;
    [Test]
    procedure NowUtcMatchesTheUtcClock;
    [Test]
    procedure IsoIgnoresTheLocaleTimeSeparator;
    [Test]
    procedure UnixMsRoundTripIsExact;
  end;

  [TestFixture]
  TLangTests = class
  public
    [Test]
    procedure ParsesEntriesAndContinuationLines;
    [Test]
    procedure SkipsHeaderAndEmptyTranslations;
    [Test]
    procedure LanguageSwitchWhileAnotherThreadTranslates;
    [Test]
    procedure UntranslatedTextIsReturnedUnchanged;
    [Test]
    procedure TranslatesStoredDesignerTexts;
  end;

  [TestFixture]
  TBackoffTests = class
  public
    [Test]
    procedure DoublesUpToMax;
    [Test]
    procedure ResetStartsOver;
    [Test]
    procedure RetryAfterWins;
    [Test]
    procedure JitterDiffersAndStaysBelowTheMaximum;
  end;

implementation

uses
  System.Classes,
  System.DateUtils,
  System.Generics.Collections,
  System.SysUtils,
  mvr.Core.Backoff,
  mvr.Core.Lang,
  mvr.Core.Time,
  mvr.Core.UpdateCheck,
  mvr.Core.Version;

const
  scOwner = 'mvanrijnen';
  scName = 'Example';

type
  /// <summary>A component with the published text properties of a designer control.</summary>
  TTextComponent = class(TComponent)
  private
    FCaption: string;
    FHint: string;
    FTitle: string;
    FItems: TStrings;
    FItemIndex: Integer;
    procedure SetItems(const AValue: TStrings);
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
  published
    property Caption: string read FCaption write FCaption;
    property Hint: string read FHint write FHint;
    property Title: string read FTitle write FTitle stored False;
    property Items: TStrings read FItems write SetItems;
    property ItemIndex: Integer read FItemIndex write FItemIndex;
  end;

constructor TTextComponent.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FItems := TStringList.Create;
  FItemIndex := -1;
end;

destructor TTextComponent.Destroy;
begin
  FreeAndNil(FItems);
  inherited Destroy;
end;

procedure TTextComponent.SetItems(const AValue: TStrings);
begin
  FItems.Assign(AValue);
end;

{ TVersionTests }

procedure TVersionTests.IsVersion(const AVersion: string; const AExpected: Boolean);
begin
  Assert.AreEqual(AExpected, TAppVersion.IsVersion(AVersion));
end;

procedure TVersionTests.CompareOrdersPartByPart;
begin
  Assert.IsTrue(TAppVersion.Compare('2026.12.12.010', '2026.12.12.009') > 0);
  Assert.IsTrue(TAppVersion.Compare('2026.12.11.100', '2026.12.12.001') < 0);
  Assert.IsTrue(TAppVersion.Compare('1.10.0', '1.9.9') > 0);
  Assert.AreEqual(0, TAppVersion.Compare('1.2.3', '1.2.3'));
end;

procedure TVersionTests.MissingPartsCountAsZero;
begin
  Assert.AreEqual(0, TAppVersion.Compare('1.2', '1.2.0.0'));
end;

procedure TVersionTests.IsNewerTreatsInvalidCurrentAsOlder;
begin
  Assert.IsTrue(TAppVersion.IsNewer('1.0.0', ''));
  Assert.IsFalse(TAppVersion.IsNewer('garbage', '1.0.0'));
  Assert.IsFalse(TAppVersion.IsNewer('1.0.0', '1.0.0'));
end;

procedure TVersionTests.FromTagStripsV;
begin
  Assert.AreEqual('2026.12.12.002', TAppVersion.FromTag('v2026.12.12.002'));
  Assert.AreEqual('1.2.3', TAppVersion.FromTag('1.2.3'));
end;

{ TUpdateCheckTests }

procedure TUpdateCheckTests.ParsesApiShape;
var
  lRelease: TReleaseInfo;
  lRepo: TGitHubRepo;
begin
  lRepo := TGitHubRepo.Create(scOwner, scName);
  Assert.IsTrue(TUpdateCheck.ParseRelease(
    '{"tag_name":"v2026.12.12.002","html_url":"https://github.com/mvanrijnen/Example/releases/tag/v2026.12.12.002"}',
    lRepo, lRelease));
  Assert.AreEqual('2026.12.12.002', lRelease.Version);
  Assert.AreEqual('https://github.com/mvanrijnen/Example/releases/tag/v2026.12.12.002', lRelease.PageUrl);
end;

procedure TUpdateCheckTests.ParsesShortManifest;
var
  lRelease: TReleaseInfo;
begin
  Assert.IsTrue(TUpdateCheck.ParseRelease('{"version":"1.2.44"}', TGitHubRepo.Create(scOwner, scName), lRelease));
  Assert.AreEqual('1.2.44', lRelease.Version);
  Assert.AreEqual('https://github.com/mvanrijnen/Example/releases/latest', lRelease.PageUrl);
end;

procedure TUpdateCheckTests.ForeignPageBecomesLatest;
var
  lRelease: TReleaseInfo;
begin
  Assert.IsTrue(TUpdateCheck.ParseRelease('{"tag_name":"v1.0","html_url":"https://evil.example/x"}',
    TGitHubRepo.Create(scOwner, scName), lRelease));
  Assert.AreEqual('https://github.com/mvanrijnen/Example/releases/latest', lRelease.PageUrl);
end;

procedure TUpdateCheckTests.RejectsGarbage;
var
  lRelease: TReleaseInfo;
begin
  Assert.IsFalse(TUpdateCheck.ParseRelease('not json', TGitHubRepo.Create(scOwner, scName), lRelease));
  Assert.IsFalse(TUpdateCheck.ParseRelease('{"tag_name":"vX"}', TGitHubRepo.Create(scOwner, scName), lRelease));
  Assert.IsFalse(TUpdateCheck.ParseRelease('[]', TGitHubRepo.Create(scOwner, scName), lRelease));
  Assert.IsFalse(TUpdateCheck.ParseRelease('{"version": 142}', TGitHubRepo.Create(scOwner, scName), lRelease),
    'a number is no version');
  Assert.IsFalse(TUpdateCheck.ParseRelease('{"version": {"a": 1}}', TGitHubRepo.Create(scOwner, scName), lRelease),
    'an object is no version');
  Assert.IsFalse(TUpdateCheck.ParseRelease('{"tag_name": ["v1.0"]}', TGitHubRepo.Create(scOwner, scName), lRelease),
    'an array is no version');
  Assert.IsFalse(TUpdateCheck.ParseRelease('{"version": "latest"}', TGitHubRepo.Create(scOwner, scName), lRelease));
end;

procedure TUpdateCheckTests.BuildVersionJsonRoundTrips;
var
  lRepo: TGitHubRepo;
  lRelease: TReleaseInfo;
begin
  lRepo := TGitHubRepo.Create(scOwner, scName);
  Assert.IsTrue(TUpdateCheck.ParseRelease(TUpdateCheck.BuildVersionJson(lRepo, '2026.1.2.3'), lRepo, lRelease));
  Assert.AreEqual('2026.1.2.3', lRelease.Version);
  Assert.AreEqual(lRepo.ReleasesUrl + '/tag/v2026.1.2.3', lRelease.PageUrl);
  Assert.AreEqual(lRepo.ReleaseTagUrl('2026.1.2.3'), lRelease.PageUrl);
end;

procedure TUpdateCheckTests.AllowedDownloadUrls;
begin
  Assert.IsTrue(TUpdateCheck.IsAllowedDownloadUrl('https://github.com/x'));
  Assert.IsTrue(TUpdateCheck.IsAllowedDownloadUrl('https://release-assets.githubusercontent.com/a?b'));
  Assert.IsFalse(TUpdateCheck.IsAllowedDownloadUrl('http://github.com/x'));
  Assert.IsFalse(TUpdateCheck.IsAllowedDownloadUrl('https://github.com.evil.example/x'));
  Assert.IsFalse(TUpdateCheck.IsAllowedDownloadUrl('https://evilgithubusercontent.com/x'));
end;

procedure TUpdateCheckTests.DownloadUrlHostCannotBeFaked;
begin
  Assert.IsFalse(TUpdateCheck.IsAllowedDownloadUrl('https://evil.example?.githubusercontent.com'));
  Assert.IsFalse(TUpdateCheck.IsAllowedDownloadUrl('https://evil.example#.githubusercontent.com/x'));
  Assert.IsFalse(TUpdateCheck.IsAllowedDownloadUrl('https://evil.example\@github.com/x'));
  Assert.IsFalse(TUpdateCheck.IsAllowedDownloadUrl('https://user@github.com/x'));
  Assert.IsFalse(TUpdateCheck.IsAllowedDownloadUrl('https://a.githubusercontent.com:8443/x'));
  Assert.IsTrue(TUpdateCheck.IsAllowedDownloadUrl('https://GitHub.com/x'));
end;

procedure TUpdateCheckTests.IsDue;
var
  lNow: TDateTime;
begin
  lNow := EncodeDateTime(2026, 12, 12, 12, 0, 0, 0);
  Assert.IsTrue(TUpdateCheck.IsDue(0, lNow));
  Assert.IsFalse(TUpdateCheck.IsDue(IncHour(lNow, -23), lNow));
  Assert.IsTrue(TUpdateCheck.IsDue(IncHour(lNow, -24), lNow));
  Assert.IsTrue(TUpdateCheck.IsDue(IncHour(lNow, 2), lNow), 'a last check in the future must count as due');
end;

{ TTimeTests }

procedure TTimeTests.IsoRoundTrip;
var
  lUtc: TDateTime;
  lParsed: TDateTime;
begin
  lUtc := EncodeDateTime(2026, 12, 12, 19, 15, 44, 123);
  Assert.AreEqual('2026-12-12T19:15:44.123Z', ToIso8601Utc(lUtc));
  Assert.IsTrue(TryIso8601ToUtc(ToIso8601Utc(lUtc), lParsed));
  Assert.AreEqual(Int64(0), MilliSecondsBetween(lUtc, lParsed));
end;

procedure TTimeTests.IsoWithOffsetIsConvertedToUtc;
var
  lParsed: TDateTime;
begin
  Assert.IsTrue(TryIso8601ToUtc('2026-12-12T20:00:00+01:00', lParsed));
  Assert.AreEqual(Int64(0), MilliSecondsBetween(EncodeDateTime(2026, 12, 12, 19, 0, 0, 0), lParsed));
  Assert.IsFalse(TryIso8601ToUtc('yesterday', lParsed));
end;

procedure TTimeTests.UnixMsRoundTrip;
var
  lUtc: TDateTime;
begin
  lUtc := EncodeDateTime(2026, 12, 12, 0, 0, 0, 500);
  Assert.AreEqual(Int64(1797033600500), UtcToUnixMs(lUtc));
  Assert.AreEqual(Int64(0), MilliSecondsBetween(lUtc, UnixMsToUtc(1797033600500)));
  Assert.AreEqual(Int64(0), UtcToUnixMs(UnixMsToUtc(0)));
end;

procedure TTimeTests.NowUtcMatchesTheUtcClock;
var
  lBefore: TDateTime;
  lUtc: TDateTime;
  lAfter: TDateTime;
begin
  // Unambiguous local time converted to UTC must agree with NowUtc; skip the repeated DST hour itself.
  lBefore := Now;
  lUtc := NowUtc;
  lAfter := Now;
  if TTimeZone.Local.IsAmbiguousTime(lBefore) or TTimeZone.Local.IsAmbiguousTime(lAfter) then
  begin
    Assert.Pass('local time is ambiguous right now');
  end;
  Assert.IsTrue(lUtc >= IncSecond(TTimeZone.Local.ToUniversalTime(lBefore), -1), 'NowUtc too early');
  Assert.IsTrue(lUtc <= IncSecond(TTimeZone.Local.ToUniversalTime(lAfter), 1), 'NowUtc too late');
end;

procedure TTimeTests.IsoIgnoresTheLocaleTimeSeparator;
var
  lSaved: TFormatSettings;
begin
  lSaved := FormatSettings;
  try
    FormatSettings.TimeSeparator := '.';
    FormatSettings.DateSeparator := '/';
    FormatSettings.DecimalSeparator := ',';
    Assert.AreEqual('2026-12-12T19:15:44.123Z', ToIso8601Utc(EncodeDateTime(2026, 12, 12, 19, 15, 44, 123)));
  finally
    FormatSettings := lSaved;
  end;
end;

/// <summary>The nearest TDateTime to Unix milliseconds: the whole count since 1899-12-30 divided once (on or after
/// that date), as the RTL's TimeStampToDateTime does.</summary>
function ExpectedUtcOf(const AUnixMs: Int64): TDateTime;
var
  lTotalMs: Int64;
begin
  lTotalMs := Int64(Trunc(UnixDateDelta)) * MSecsPerDay + AUnixMs;
  Result := lTotalMs / MSecsPerDay;
end;

procedure TTimeTests.UnixMsRoundTripIsExact;
const
  // 1900-01-01 .. 2100-01-01 UTC in Unix milliseconds.
  cFirst = Int64(-2208988800000);
  cLast = Int64(4102444800000);
  cLcgMultiplier = UInt64(6364136223846793005);
  cLcgIncrement = UInt64(1442695040888963407);
var
  lSeed: UInt64;
  lIndex: Integer;
  lMs: Int64;
  lFailures: Integer;
  lFirstFailure: string;
  lInexact: Integer;
begin
  lFailures := 0;
  lFirstFailure := '';
  lInexact := 0;
  lSeed := 20261213;
  for lIndex := 0 to 199999 do
  begin
    // Fixed linear congruential sequence, so a failure is reproducible.
    lSeed := lSeed * cLcgMultiplier + cLcgIncrement;
    lMs := cFirst + Int64((lSeed shr 11) mod UInt64(cLast - cFirst));
    if UtcToUnixMs(UnixMsToUtc(lMs)) <> lMs then
    begin
      Inc(lFailures);
      if lFirstFailure = '' then
      begin
        lFirstFailure := Format('%d gives %d', [lMs, UtcToUnixMs(UnixMsToUtc(lMs))]);
      end;
    end;
    // Bit-exact: the nearest TDateTime, as the RTL's own conversions produce it.
    if UnixMsToUtc(lMs) <> ExpectedUtcOf(lMs) then
    begin
      Inc(lInexact);
    end;
  end;
  for lMs in [Int64(-1), Int64(-999), Int64(-1000), Int64(-1001), Int64(1), Int64(999), Int64(1000), Int64(1797033600999)] do
  begin
    Assert.AreEqual(lMs, UtcToUnixMs(UnixMsToUtc(lMs)));
  end;
  Assert.AreEqual(0, lFailures, Format('%d values did not round-trip, first: %s', [lFailures, lFirstFailure]));
  Assert.AreEqual(0, lInexact, Format('%d values are not the nearest TDateTime', [lInexact]));
  Assert.AreEqual(Int64(0), MilliSecondsBetween(EncodeDateTime(1969, 12, 31, 23, 59, 59, 999), UnixMsToUtc(-1)));
end;

{ TLangTests }

procedure TLangTests.ParsesEntriesAndContinuationLines;
var
  lCatalogue: TDictionary<string, string>;
begin
  lCatalogue := TDictionary<string, string>.Create;
  try
    ParsePoCatalogue(
      'msgid "Opslaan"' + sLineBreak + 'msgstr "Save"' + sLineBreak + sLineBreak +
      'msgid "Lange "' + sLineBreak + '"tekst"' + sLineBreak + 'msgstr "Long "' + sLineBreak + '"text"' + sLineBreak +
      'msgid "Met \"quotes\""' + sLineBreak + 'msgstr "With \"quotes\""' + sLineBreak, lCatalogue);
    Assert.AreEqual('Save', lCatalogue['Opslaan']);
    Assert.AreEqual('Long text', lCatalogue['Lange tekst']);
    Assert.AreEqual('With "quotes"', lCatalogue['Met "quotes"']);
  finally
    lCatalogue.Free;
  end;
end;

procedure TLangTests.SkipsHeaderAndEmptyTranslations;
var
  lCatalogue: TDictionary<string, string>;
begin
  lCatalogue := TDictionary<string, string>.Create;
  try
    ParsePoCatalogue('msgid ""' + sLineBreak + 'msgstr "Content-Type: text/plain"' + sLineBreak +
      'msgid "Leeg"' + sLineBreak + 'msgstr ""' + sLineBreak, lCatalogue);
    Assert.AreEqual(0, Integer(lCatalogue.Count));
  finally
    lCatalogue.Free;
  end;
end;

procedure TLangTests.UntranslatedTextIsReturnedUnchanged;
begin
  SetUiLanguage('nl');
  Assert.AreEqual('Niet vertaald', _('Niet vertaald'));
end;

procedure TLangTests.TranslatesStoredDesignerTexts;
var
  lCatalogue: TDictionary<string, string>;
  lControl: TTextComponent;
  lForm: TComponent;
begin
  lCatalogue := nil;
  lForm := nil;
  try
    lCatalogue := TDictionary<string, string>.Create;
    lCatalogue.Add('Opslaan', 'Save');
    lCatalogue.Add('Hulp', 'Help');
    lCatalogue.Add('Titel', 'Title');
    lCatalogue.Add('Licht', 'Light');
    lCatalogue.Add('Donker', 'Dark');
    lForm := TComponent.Create(nil);
    lControl := TTextComponent.Create(lForm);
    lControl.Caption := '&Opslaan';
    lControl.Hint := 'Hulp';
    lControl.Title := 'Titel';
    lControl.Items.Add('Licht');
    lControl.Items.Add('Donker');
    lControl.ItemIndex := 1;
    TranslateComponentWith(lForm, lCatalogue);
    // An owned component is reached, the accelerator does not stop the lookup, not stored values stay as they are.
    Assert.AreEqual('Save', lControl.Caption);
    Assert.AreEqual('Help', lControl.Hint);
    Assert.AreEqual('Titel', lControl.Title);
    Assert.AreEqual('Light', lControl.Items[0]);
    Assert.AreEqual('Dark', lControl.Items[1]);
    Assert.AreEqual(1, lControl.ItemIndex);
    // Without a catalogue (Dutch) nothing changes.
    lControl.Caption := 'Opslaan';
    TranslateComponentWith(lForm, nil);
    Assert.AreEqual('Opslaan', lControl.Caption);
  finally
    FreeAndNil(lForm);
    FreeAndNil(lCatalogue);
  end;
end;

{ TBackoffTests }

procedure TBackoffTests.DoublesUpToMax;
var
  lBackoff: TBackoff;
begin
  lBackoff := TBackoff.Create(100, 500, False);
  Assert.AreEqual(Cardinal(100), lBackoff.NextDelayMs);
  Assert.AreEqual(Cardinal(200), lBackoff.NextDelayMs);
  Assert.AreEqual(Cardinal(400), lBackoff.NextDelayMs);
  Assert.AreEqual(Cardinal(500), lBackoff.NextDelayMs);
  Assert.AreEqual(Cardinal(500), lBackoff.NextDelayMs);
  Assert.AreEqual(5, lBackoff.Attempts);
end;

procedure TBackoffTests.ResetStartsOver;
var
  lBackoff: TBackoff;
begin
  lBackoff := TBackoff.Create(100, 500, False);
  lBackoff.NextDelayMs;
  lBackoff.NextDelayMs;
  lBackoff.Reset;
  Assert.AreEqual(Cardinal(100), lBackoff.NextDelayMs);
end;

procedure TBackoffTests.RetryAfterWins;
var
  lBackoff: TBackoff;
  lDelay: Cardinal;
  i: Integer;
begin
  lBackoff := TBackoff.Create(100, 500, False);
  Assert.AreEqual(Cardinal(3000), lBackoff.NextDelayMs(3000));
  lBackoff := TBackoff.Create(1000, 1000, True);
  for i := 1 to 50 do
  begin
    lDelay := lBackoff.NextDelayMs;
    Assert.IsTrue((lDelay >= 800) and (lDelay <= 1200), 'jitter stays within 20 %');
  end;
end;

procedure TBackoffTests.JitterDiffersAndStaysBelowTheMaximum;
var
  lFirst: TBackoff;
  lSecond: TBackoff;
  lDelay: Cardinal;
  lIsDifferent: Boolean;
  i: Integer;
begin
  lFirst := TBackoff.Create(60000, 60000);
  lSecond := TBackoff.Create(60000, 60000);
  lIsDifferent := False;
  for i := 1 to 50 do
  begin
    lDelay := lFirst.NextDelayMs;
    Assert.IsTrue((lDelay >= 48000) and (lDelay <= 60000), 'within the jitter and the maximum');
    if lDelay <> lSecond.NextDelayMs then
    begin
      lIsDifferent := True;
    end;
  end;
  Assert.IsTrue(lIsDifferent, 'two backoffs do not run in step');
end;

procedure TLangTests.LanguageSwitchWhileAnotherThreadTranslates;
const
  scDutchText = 'Gestopt.';
var
  lThread: TThread;
  lIsWrong: Boolean;
  lUntil: UInt64;
begin
  lIsWrong := False;
  lThread := TThread.CreateAnonymousThread(
    procedure
    var
      lText: string;
    begin
      while not TThread.CheckTerminated do
      begin
        lText := _(scDutchText);
        if (lText <> scDutchText) and (lText <> 'Stopped.') then
        begin
          lIsWrong := True;
        end;
      end;
    end);
  lThread.FreeOnTerminate := False;
  try
    lThread.Start;
    lUntil := MonotonicMs + 300;
    while MonotonicMs < lUntil do
    begin
      SetUiLanguage('en');
      SetUiLanguage('nl');
    end;
    lThread.Terminate;
    lThread.WaitFor;
    Assert.IsNull(lThread.FatalException, 'the translating thread must not fail');
    Assert.IsFalse(lIsWrong);
    SetUiLanguage('en');
    Assert.AreEqual('Stopped.', _(scDutchText));
    Assert.AreEqual('en', UiLanguageCode);
  finally
    SetUiLanguage('nl');
    lThread.Free;
  end;
  Assert.AreEqual(scDutchText, _(scDutchText));
end;

initialization
  TDUnitX.RegisterTestFixture(TVersionTests);
  TDUnitX.RegisterTestFixture(TUpdateCheckTests);
  TDUnitX.RegisterTestFixture(TTimeTests);
  TDUnitX.RegisterTestFixture(TLangTests);
  TDUnitX.RegisterTestFixture(TBackoffTests);

end.
