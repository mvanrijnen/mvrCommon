unit mvr.Tests.Config;

{ Tests of mvr.Core.Config: mapping every supported type, strict errors with their path, exact decimals through a
  converter, writing (with comments) and reading back, JSON input and conversion, a free subtree as JSON. }

interface

uses
  System.SysUtils,
  System.Rtti,
  System.Generics.Collections,
  DUnitX.TestFramework,
  VSoft.YAML,
  mvr.Core.Config;

type
  {$SCOPEDENUMS ON}
  TConfigLevel = (Debug, Info, Warning);
  {$SCOPEDENUMS OFF}

  /// <summary>An exact decimal kept as text, like a money amount in a project.</summary>
  TExactDecimal = record
    Text: string;
  end;

  TConfigSub = class
  strict private
    FHost: string;
    FPort: Integer;
  public
    constructor Create;
    property Host: string read FHost write FHost;
    property Port: Integer read FPort write FPort;
  end;

  TConfigItem = class
  strict private
    FName: string;
    FLevel: TConfigLevel;
    FWeight: Double;
  public
    [ConfigRequired]
    property Name: string read FName write FName;
    property Level: TConfigLevel read FLevel write FLevel;
    property Weight: Double read FWeight write FWeight;
  end;

  TConfigRoot = class
  strict private
    FName: string;
    FPort: Integer;
    FEnabled: Boolean;
    FLevel: TConfigLevel;
    FRatio: Double;
    FPrice: Currency;
    FStarted: TDateTime;
    FTags: TArray<string>;
    FSub: TConfigSub;
    FItems: TObjectList<TConfigItem>;
    FNames: TList<string>;
    FOptions: IYAMLValue;
    FAmount: TExactDecimal;
    FMaxCount: Cardinal;
    FIgnored: string;
    FBig: Int64;
  public
    constructor Create;
    destructor Destroy; override;
    [ConfigRequired]
    [ConfigComment('Name of the instance|shown in the log')]
    property Name: string read FName write FName;
    property Port: Integer read FPort write FPort;
    property Enabled: Boolean read FEnabled write FEnabled;
    property Level: TConfigLevel read FLevel write FLevel;
    property Ratio: Double read FRatio write FRatio;
    property Price: Currency read FPrice write FPrice;
    property Started: TDateTime read FStarted write FStarted;
    property Tags: TArray<string> read FTags write FTags;
    property Sub: TConfigSub read FSub;
    property Items: TObjectList<TConfigItem> read FItems;
    property Names: TList<string> read FNames;
    property Options: IYAMLValue read FOptions write FOptions;
    property Amount: TExactDecimal read FAmount write FAmount;
    [ConfigKey('max-count')]
    property MaxCount: Cardinal read FMaxCount write FMaxCount;
    [ConfigIgnore]
    property Ignored: string read FIgnored write FIgnored;
    property Big: Int64 read FBig write FBig;
  end;

  TConfigNumbers = class
  strict private
    FSmall: Single;
    FLarge: Double;
    FCount: UInt64;
  public
    property Small: Single read FSmall write FSmall;
    property Large: Double read FLarge write FLarge;
    property Count: UInt64 read FCount write FCount;
  end;

  [ConfigAllowUnknown]
  TConfigLoose = class
  strict private
    FName: string;
  public
    property Name: string read FName write FName;
  end;

  [TestFixture]
  TConfigTests = class
  strict private
    procedure ExpectError(const AYaml, APath: string);
  public
    [Test]
    procedure LoadsEveryType;
    [Test]
    procedure AbsentKeysKeepTheDefaults;
    [Test]
    procedure UnknownKeyIsAnError;
    [Test]
    procedure MissingRequiredKeyIsAnError;
    [Test]
    procedure WrongValuesAreErrorsWithTheirPath;
    [Test]
    procedure DuplicateKeyAndSyntaxErrorsAreConfigErrors;
    [Test]
    procedure AllowUnknownIgnoresExtraKeys;
    [Test]
    procedure WritesAndReadsBack;
    [Test]
    procedure ReadsJson;
    [Test]
    procedure ConvertsAJsonFile;
    [Test]
    procedure FreeSubtreeAsJsonKeepsNumberText;
    [Test]
    procedure SecretsComeFromSecretsTxt;
    [Test]
    procedure SecretsFileCanBeNamed;
    [Test]
    procedure SecretErrorsNameTheirPlace;
    [Test]
    procedure SecretValueIsNotInAnError;
    [Test]
    procedure SecretInAFreeSubtreeIsPlainJson;
    [Test]
    procedure NumbersKeepTheirValue;
    [Test]
    procedure FileThatIsNotUtf8IsAConfigError;
  end;

implementation

uses
  System.IOUtils,
  System.JSON,
  System.DateUtils,
  mvr.Core.Files;

const
  scFullYaml =
    'name: demo' + sLineBreak +
    'port: 8080' + sLineBreak +
    'enabled: true' + sLineBreak +
    'level: warning' + sLineBreak +
    'ratio: 0.25' + sLineBreak +
    'price: 12.3456' + sLineBreak +
    'started: 2026-12-13T10:15:00Z' + sLineBreak +
    'tags: [a, "b c"]' + sLineBreak +
    'sub:' + sLineBreak +
    '  host: example.org' + sLineBreak +
    '  port: 443' + sLineBreak +
    'items:' + sLineBreak +
    '  - name: one' + sLineBreak +
    '    level: Info' + sLineBreak +
    '    weight: 1.5' + sLineBreak +
    '  - name: two' + sLineBreak +
    'names: [x, y, z]' + sLineBreak +
    'options:' + sLineBreak +
    '  depth: 0.10' + sLineBreak +
    '  list: [1, 2]' + sLineBreak +
    'amount: 0.10' + sLineBreak +
    'max-count: 4000000000' + sLineBreak +
    'big: -9000000000';

{ TConfigSub }

constructor TConfigSub.Create;
begin
  inherited Create;
  FHost := 'localhost';
  FPort := 80;
end;

{ TConfigRoot }

constructor TConfigRoot.Create;
begin
  inherited Create;
  FPort := 1234;
  FLevel := TConfigLevel.Info;
  FSub := TConfigSub.Create;
  FItems := TObjectList<TConfigItem>.Create;
  FNames := TList<string>.Create;
end;

destructor TConfigRoot.Destroy;
begin
  FreeAndNil(FNames);
  FreeAndNil(FItems);
  FreeAndNil(FSub);
  inherited Destroy;
end;

{ TConfigTests }

procedure TConfigTests.ExpectError(const AYaml, APath: string);
var
  lRoot: TConfigRoot;
  lRaised: Boolean;
begin
  lRoot := TConfigRoot.Create;
  try
    lRaised := False;
    try
      TConfig.LoadFromString(AYaml, lRoot);
    except
      on E: EConfigError do
      begin
        lRaised := True;
        Assert.AreEqual(APath, E.Path, E.Message);
      end;
    end;
    Assert.IsTrue(lRaised, 'no EConfigError for ' + APath);
  finally
    lRoot.Free;
  end;
end;

procedure TConfigTests.LoadsEveryType;
var
  lRoot: TConfigRoot;
begin
  lRoot := TConfigRoot.Create;
  try
    TConfig.LoadFromString(scFullYaml, lRoot);
    Assert.AreEqual('demo', lRoot.Name);
    Assert.AreEqual(8080, lRoot.Port);
    Assert.IsTrue(lRoot.Enabled);
    Assert.AreEqual(Ord(TConfigLevel.Warning), Ord(lRoot.Level));
    Assert.AreEqual(Double(0.25), lRoot.Ratio, 0);
    Assert.AreEqual('12.3456', CurrToStr(lRoot.Price, TFormatSettings.Invariant));
    Assert.AreEqual(EncodeDateTime(2026, 12, 13, 10, 15, 0, 0), lRoot.Started, 0);
    Assert.AreEqual(2, Integer(Length(lRoot.Tags)));
    Assert.AreEqual('b c', lRoot.Tags[1]);
    Assert.AreEqual('example.org', lRoot.Sub.Host);
    Assert.AreEqual(443, lRoot.Sub.Port);
    Assert.AreEqual(2, Integer(lRoot.Items.Count));
    Assert.AreEqual('one', lRoot.Items[0].Name);
    Assert.AreEqual(Ord(TConfigLevel.Info), Ord(lRoot.Items[0].Level));
    Assert.AreEqual(Double(1.5), lRoot.Items[0].Weight, 0);
    Assert.AreEqual('two', lRoot.Items[1].Name);
    Assert.AreEqual(3, Integer(lRoot.Names.Count));
    Assert.AreEqual('z', lRoot.Names[2]);
    Assert.IsNotNull(lRoot.Options);
    Assert.AreEqual('0.10', lRoot.Options.Values['depth'].RawValue);
    Assert.AreEqual('0.10', lRoot.Amount.Text, 'the converter gets the literal text');
    Assert.IsTrue(lRoot.MaxCount = 4000000000);
    Assert.IsTrue(lRoot.Big = -9000000000);
  finally
    lRoot.Free;
  end;
end;

procedure TConfigTests.AbsentKeysKeepTheDefaults;
var
  lRoot: TConfigRoot;
begin
  lRoot := TConfigRoot.Create;
  try
    TConfig.LoadFromString('name: only', lRoot);
    Assert.AreEqual(1234, lRoot.Port);
    Assert.AreEqual(Ord(TConfigLevel.Info), Ord(lRoot.Level));
    Assert.AreEqual('localhost', lRoot.Sub.Host);
    Assert.AreEqual(0, Integer(lRoot.Items.Count));
  finally
    lRoot.Free;
  end;
end;

procedure TConfigTests.UnknownKeyIsAnError;
begin
  ExpectError('name: x' + sLineBreak + 'colour: red', 'colour');
  ExpectError('name: x' + sLineBreak + 'sub:' + sLineBreak + '  hots: y', 'sub.hots');
  ExpectError('name: x' + sLineBreak + 'items:' + sLineBreak + '  - name: a' + sLineBreak + '    wieght: 2',
    'items[0].wieght');
  ExpectError('name: x' + sLineBreak + 'ignored: y', 'ignored');
end;

procedure TConfigTests.MissingRequiredKeyIsAnError;
begin
  ExpectError('port: 1', 'name');
  ExpectError('name: x' + sLineBreak + 'items:' + sLineBreak + '  - level: info', 'items[0].name');
end;

procedure TConfigTests.WrongValuesAreErrorsWithTheirPath;
begin
  ExpectError('name: x' + sLineBreak + 'port: abc', 'port');
  ExpectError('name: x' + sLineBreak + 'port: 0x1F', 'port');
  ExpectError('name: x' + sLineBreak + 'port: 1.5', 'port');
  ExpectError('name: x' + sLineBreak + 'port: "8080"', 'port');
  ExpectError('name: x' + sLineBreak + 'ratio: "0.5"', 'ratio');
  ExpectError('name: x' + sLineBreak + 'port: 3000000000', 'port');
  ExpectError('name: x' + sLineBreak + 'max-count: -1', 'max-count');
  ExpectError('name: x' + sLineBreak + 'enabled: yes', 'enabled');
  ExpectError('name: x' + sLineBreak + 'level: loud', 'level');
  ExpectError('name: x' + sLineBreak + 'ratio: 1_000', 'ratio');
  ExpectError('name: x' + sLineBreak + 'started: tomorrow', 'started');
  ExpectError('name: x' + sLineBreak + 'amount: abc', 'amount');
  ExpectError('name: x' + sLineBreak + 'amount: ~', 'amount');
  ExpectError('name: x' + sLineBreak + 'sub: 5', 'sub');
  ExpectError('name: x' + sLineBreak + 'items: 5', 'items');
  ExpectError('name: [a]', 'name');
  ExpectError('name: x' + sLineBreak + 'tags: [[a]]', 'tags[0]');
  ExpectError('- a' + sLineBreak + '- b', '/');
end;

procedure TConfigTests.DuplicateKeyAndSyntaxErrorsAreConfigErrors;
begin
  ExpectError('name: a' + sLineBreak + 'name: b', '/');
  ExpectError('name: a' + sLineBreak + ' port: [1', '/');
end;

procedure TConfigTests.AllowUnknownIgnoresExtraKeys;
var
  lLoose: TConfigLoose;
begin
  lLoose := TConfigLoose.Create;
  try
    TConfig.LoadFromString('name: a' + sLineBreak + 'extra: 1', lLoose);
    Assert.AreEqual('a', lLoose.Name);
  finally
    lLoose.Free;
  end;
end;

procedure TConfigTests.WritesAndReadsBack;
var
  lRoot: TConfigRoot;
  lCopy: TConfigRoot;
  lText: string;
begin
  lRoot := TConfigRoot.Create;
  lCopy := TConfigRoot.Create;
  try
    TConfig.LoadFromString(scFullYaml, lRoot);
    lRoot.Ignored := 'not written';
    lText := TConfig.SaveToString(lRoot);
    Assert.Contains(lText, '# Name of the instance');
    Assert.Contains(lText, '# shown in the log');
    Assert.Contains(lText, 'amount: 0.10', 'written as a plain number, digit for digit');
    Assert.DoesNotContain(lText, 'not written');
    TConfig.LoadFromString(lText, lCopy);
    Assert.AreEqual(lRoot.Name, lCopy.Name);
    Assert.AreEqual(lRoot.Port, lCopy.Port);
    Assert.IsTrue(lRoot.Enabled = lCopy.Enabled);
    Assert.AreEqual(Ord(lRoot.Level), Ord(lCopy.Level));
    Assert.AreEqual(lRoot.Ratio, lCopy.Ratio, 0);
    Assert.IsTrue(lRoot.Price = lCopy.Price);
    Assert.AreEqual(lRoot.Started, lCopy.Started, OneMillisecond / 2);
    Assert.AreEqual(lRoot.Tags[1], lCopy.Tags[1]);
    Assert.AreEqual(lRoot.Sub.Host, lCopy.Sub.Host);
    Assert.AreEqual(Integer(lRoot.Items.Count), Integer(lCopy.Items.Count));
    Assert.AreEqual(lRoot.Items[0].Weight, lCopy.Items[0].Weight, 0);
    Assert.AreEqual(Integer(lRoot.Names.Count), Integer(lCopy.Names.Count));
    Assert.AreEqual('0.10', lCopy.Options.Values['depth'].RawValue);
    Assert.AreEqual('0.10', lCopy.Amount.Text);
    Assert.IsTrue(lRoot.MaxCount = lCopy.MaxCount);
    Assert.IsTrue(lRoot.Big = lCopy.Big);
  finally
    lCopy.Free;
    lRoot.Free;
  end;
end;

procedure TConfigTests.ReadsJson;
var
  lRoot: TConfigRoot;
begin
  lRoot := TConfigRoot.Create;
  try
    TConfig.LoadFromString('{"name": "j", "port": 9, "amount": 1.50, "items": [{"name": "i"}]}', lRoot);
    Assert.AreEqual('j', lRoot.Name);
    Assert.AreEqual(9, lRoot.Port);
    Assert.AreEqual('1.50', lRoot.Amount.Text);
    Assert.AreEqual('i', lRoot.Items[0].Name);
  finally
    lRoot.Free;
  end;
end;

procedure TConfigTests.ConvertsAJsonFile;
var
  lDir: string;
  lJson: string;
  lYaml: string;
  lRoot: TConfigRoot;
begin
  lDir := TPath.Combine(TPath.GetTempPath, 'mvrConfigTest-' + IntToStr(Random(MaxInt)));
  ForceDirectories(lDir);
  lRoot := TConfigRoot.Create;
  try
    lJson := TPath.Combine(lDir, 'app.json');
    lYaml := TPath.Combine(lDir, 'app.yaml');
    TAtomicFile.WriteText(lJson, '{' + sLineBreak + #9'"name": "file",' + sLineBreak + #9'"amount": "2.000"' +
      sLineBreak + '}');
    TConfig.ConvertJsonFile(lJson, lYaml);
    Assert.IsTrue(FileExists(lYaml));
    TConfig.LoadFromFile(lYaml, lRoot);
    Assert.AreEqual('file', lRoot.Name);
    Assert.AreEqual('2.000', lRoot.Amount.Text);
  finally
    lRoot.Free;
    TDirectory.Delete(lDir, True);
  end;
end;

function NewTempDir: string;
begin
  Result := TPath.Combine(TPath.GetTempPath, 'mvrConfigTest-' + IntToStr(Random(MaxInt)));
  ForceDirectories(Result);
end;

procedure TConfigTests.SecretsComeFromSecretsTxt;
var
  lDir: string;
  lRoot: TConfigRoot;
begin
  lDir := NewTempDir;
  lRoot := TConfigRoot.Create;
  try
    TAtomicFile.WriteText(TPath.Combine(lDir, 'secrets.txt'), '# tokens' + sLineBreak + sLineBreak +
      'api-key: abc:def' + sLineBreak + 'host :  db.local ' + sLineBreak);
    TAtomicFile.WriteText(TPath.Combine(lDir, 'app.yaml'), 'name: ${api-key}' + sLineBreak +
      'sub:' + sLineBreak + '  host: tcp://${host}:5432 $${literal}' + sLineBreak +
      'tags: [x, "${ host }"]' + sLineBreak + 'options:' + sLineBreak + '  key: ${api-key}');
    TConfig.LoadFromFile(TPath.Combine(lDir, 'app.yaml'), lRoot);
    // The whole value, within a text (a value may hold a colon), in a list, and in a free subtree.
    Assert.AreEqual('abc:def', lRoot.Name);
    Assert.AreEqual('tcp://db.local:5432 ${literal}', lRoot.Sub.Host);
    Assert.AreEqual('db.local', lRoot.Tags[1]);
    Assert.AreEqual('abc:def', lRoot.Options.AsMapping.Items['key'].AsString);
    // Parsing alone keeps the placeholders, so a conversion never writes secrets out.
    Assert.AreEqual('${api-key}',
      TConfig.ParseFile(TPath.Combine(lDir, 'app.yaml')).Root.AsMapping.Items['name'].AsString);
  finally
    lRoot.Free;
    TDirectory.Delete(lDir, True);
  end;
end;

procedure TConfigTests.SecretsFileCanBeNamed;
var
  lDir: string;
  lRoot: TConfigRoot;
begin
  lDir := NewTempDir;
  lRoot := TConfigRoot.Create;
  try
    ForceDirectories(TPath.Combine(lDir, 'private'));
    TAtomicFile.WriteText(TPath.Combine(lDir, 'secrets.txt'), 'token: wrong');
    TAtomicFile.WriteText(TPath.Combine(TPath.Combine(lDir, 'private'), 'keys.txt'), 'token: right');
    TAtomicFile.WriteText(TPath.Combine(lDir, 'app.yaml'), 'secrets: private/keys.txt' + sLineBreak +
      'name: ${token}');
    // The key "secrets" is not an unknown key: it is taken out before mapping.
    TConfig.LoadFromFile(TPath.Combine(lDir, 'app.yaml'), lRoot);
    Assert.AreEqual('right', lRoot.Name);
  finally
    lRoot.Free;
    TDirectory.Delete(lDir, True);
  end;
end;

procedure TConfigTests.SecretErrorsNameTheirPlace;
var
  lDir: string;

  procedure Expect(const AYaml, ASecrets, APathPart: string);
  var
    lRoot: TConfigRoot;
  begin
    if ASecrets <> '' then
    begin
      TAtomicFile.WriteText(TPath.Combine(lDir, 'secrets.txt'), ASecrets);
    end
    else if FileExists(TPath.Combine(lDir, 'secrets.txt')) then
    begin
      TFile.Delete(TPath.Combine(lDir, 'secrets.txt'));
    end;
    TAtomicFile.WriteText(TPath.Combine(lDir, 'app.yaml'), AYaml);
    lRoot := TConfigRoot.Create;
    try
      try
        TConfig.LoadFromFile(TPath.Combine(lDir, 'app.yaml'), lRoot);
        Assert.Fail('no error for ' + AYaml);
      except
        on E: EConfigError do
        begin
          Assert.Contains(E.Path, APathPart, AYaml);
        end;
      end;
    finally
      lRoot.Free;
    end;
  end;

begin
  lDir := NewTempDir;
  try
    Expect('sub:' + sLineBreak + '  host: ${nope}', 'token: x', 'sub.host');
    Expect('tags: [a, "${nope}"]', 'token: x', 'tags[1]');
    Expect('name: ${token}', '', 'name');
    Expect('name: ${token', 'token: x', 'name');
    Expect('secrets: missing.txt' + sLineBreak + 'name: x', '', 'secrets');
    Expect('secrets: [a]' + sLineBreak + 'name: x', '', 'secrets');
    Expect('name: ${token}', 'token x', 'secrets.txt');
    Expect('name: ${token}', 'token: x' + sLineBreak + 'token: y', 'secrets.txt');
  finally
    TDirectory.Delete(lDir, True);
  end;
end;

procedure TConfigTests.FreeSubtreeAsJsonKeepsNumberText;
var
  lRoot: TConfigRoot;
  lJson: TJSONValue;
begin
  lRoot := TConfigRoot.Create;
  try
    TConfig.LoadFromString(scFullYaml, lRoot);
    lJson := TConfig.ToJson(lRoot.Options);
    try
      Assert.IsTrue(lJson is TJSONObject);
      Assert.AreEqual('0.10', TJSONObject(lJson).GetValue('depth').Value);
      Assert.AreEqual(2, TJSONArray(TJSONObject(lJson).GetValue('list')).Count);
    finally
      lJson.Free;
    end;
  finally
    lRoot.Free;
  end;
end;

function DecimalFromText(const AText: string; out AValue: TValue): Boolean;
var
  lDecimal: TExactDecimal;
  lNumber: Double;
begin
  Result := TryStrToFloat(AText, lNumber, TFormatSettings.Invariant);
  lDecimal.Text := AText;
  AValue := TValue.From<TExactDecimal>(lDecimal);
end;

function DecimalToText(const AValue: TValue): string;
begin
  Result := AValue.AsType<TExactDecimal>.Text;
end;

procedure TConfigTests.SecretValueIsNotInAnError;
var
  lDir: string;
  lRoot: TConfigRoot;
  lYaml: string;
begin
  lDir := NewTempDir;
  try
    TAtomicFile.WriteText(TPath.Combine(lDir, 'secrets.txt'), 'token: s3cr3t');
    for lYaml in TArray<string>.Create('port: ${token}', 'enabled: ${token}', 'level: ${token}', 'ratio: ${token}',
      'price: ${token}', 'started: ${token}', 'big: ${token}') do
    begin
      TAtomicFile.WriteText(TPath.Combine(lDir, 'app.yaml'), 'name: x' + sLineBreak + lYaml);
      lRoot := TConfigRoot.Create;
      try
        try
          TConfig.LoadFromFile(TPath.Combine(lDir, 'app.yaml'), lRoot);
          Assert.Fail('no error for ' + lYaml);
        except
          on E: EConfigError do
          begin
            Assert.IsFalse(E.Message.Contains('s3cr3t'), lYaml);
            Assert.Contains(E.Message, '***', lYaml);
          end;
        end;
      finally
        lRoot.Free;
      end;
    end;
  finally
    TDirectory.Delete(lDir, True);
  end;
end;

procedure TConfigTests.SecretInAFreeSubtreeIsPlainJson;
var
  lDir: string;
  lRoot: TConfigRoot;
  lJson: TJSONValue;
begin
  lDir := NewTempDir;
  lRoot := TConfigRoot.Create;
  try
    TAtomicFile.WriteText(TPath.Combine(lDir, 'secrets.txt'), 'token: s3cr3t');
    TAtomicFile.WriteText(TPath.Combine(lDir, 'app.yaml'),
      'name: x' + sLineBreak + 'options: {key: "${token}", list: ["${token}"]}');
    TConfig.LoadFromFile(TPath.Combine(lDir, 'app.yaml'), lRoot);
    lJson := TConfig.ToJson(lRoot.Options);
    try
      Assert.AreEqual('{"key":"s3cr3t","list":["s3cr3t"]}', lJson.ToJSON);
    finally
      lJson.Free;
    end;
  finally
    lRoot.Free;
    TDirectory.Delete(lDir, True);
  end;
end;

procedure TConfigTests.NumbersKeepTheirValue;
const
  cLastBits = 4.5E-16; // TryStrToFloat on Win64 can be off by the last bit
var
  lSource: TConfigNumbers;
  lTarget: TConfigNumbers;
  i: Integer;
begin
  lSource := TConfigNumbers.Create;
  lTarget := TConfigNumbers.Create;
  try
    lSource.Large := 0.1;
    lSource.Small := 0.1;
    lSource.Count := High(UInt64);
    Assert.Contains(TConfig.SaveToString(lSource), 'small: 0.1' + sLineBreak, 'short notation where it is exact');
    for i := 1 to 500 do
    begin
      lSource.Large := i / 7 * 1E10 / (i * i + 3);
      lSource.Small := i / 7;
      TConfig.LoadFromString(TConfig.SaveToString(lSource), lTarget);
      Assert.IsTrue(Abs(lSource.Large - lTarget.Large) <= cLastBits * lSource.Large, 'Double ' + IntToStr(i));
      Assert.IsTrue(lSource.Small = lTarget.Small, 'Single ' + IntToStr(i));
      Assert.IsTrue(lSource.Count = lTarget.Count, 'UInt64');
    end;
    Assert.WillRaise(
      procedure
      begin
        TConfig.LoadFromString('count: -1', lTarget);
      end, EConfigError);
    Assert.WillRaise(
      procedure
      begin
        TConfig.LoadFromString('count: 18446744073709551616', lTarget);
      end, EConfigError);
  finally
    lTarget.Free;
    lSource.Free;
  end;
end;

procedure TConfigTests.FileThatIsNotUtf8IsAConfigError;
var
  lDir: string;
  lFile: string;
begin
  lDir := NewTempDir;
  try
    lFile := TPath.Combine(lDir, 'ansi.yaml');
    TFile.WriteAllBytes(lFile, TBytes.Create(Ord('a'), Ord(':'), Ord(' '), $E9, Ord('b')));
    try
      TConfig.ParseFile(lFile);
      Assert.Fail('no error');
    except
      on E: EConfigError do
      begin
        Assert.AreEqual(lFile, E.Path);
      end;
    end;
  finally
    TDirectory.Delete(lDir, True);
  end;
end;

initialization
  TConfig.RegisterType(TypeInfo(TExactDecimal), DecimalFromText, DecimalToText, True);
  TDUnitX.RegisterTestFixture(TConfigTests);

end.
