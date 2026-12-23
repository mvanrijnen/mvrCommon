unit mvr.Core.Config;

(* General config reader: the public and published properties of a class are mapped onto the keys of a YAML file
  through RTTI, and back for writing. Cross-platform; the YAML parser and writer are VSoft.YAML
  (https://github.com/VSoftTechnologies/VSoft.YAML, Apache-2.0, vendored in 3thParty\VSoft.YAML).

  Origin: CoinTrader (the strict hand-written JSON reader of CoinTrader.App.Config), generalised for every project.

  Mapping
  - A property is mapped when it is public or published, readable, not marked [ConfigIgnore], and writable; an object
    property (a nested section or a list) only needs to be readable. Its key is [ConfigKey('name')] or the property
    name with a lower-case first letter (HttpPort -> httpPort). Keys are case-sensitive.
  - Defaults are whatever the constructor sets: a key that is absent leaves the property alone, unless the property
    is marked [ConfigRequired].
  - Types: string, the integer types (an unquoted YAML integer of decimal digits, range-checked), Boolean (true/false), other enumerations
    by name (case-insensitive), Single/Double/Extended, Currency (exact), TDateTime (ISO 8601, UTC), dynamic arrays of
    these, nested objects, lists (a class with Clear, Add(Item), Count and Items[], such as TObjectList<T> or
    TList<string>), IYAMLValue (a free subtree, cloned, for options that a plugin reads itself; ToJson turns one into
    System.JSON), and every type registered with RegisterType.
  - Nested objects and lists are not created by the reader: the owning class creates them in its constructor and
    frees them in its destructor. List items that are objects are created with their parameterless constructor
    Create; use an owning list (TObjectList<T>).
  - Money and other exact values: register a converter (RegisterType). It receives the literal text of the scalar
    ("0.10" stays "0.10"), never a float.

  Strictness: an unknown key (unless the class is marked [ConfigAllowUnknown]), a missing [ConfigRequired] key, a
  value of the wrong kind or out of range all raise EConfigError, whose Path names the place
  ("strategies[2].intervalMs"). Parse errors (with line and column), duplicate keys included, raise EConfigError
  too. The parser runs in YAML 1.2 core schema mode: "yes", "on" and "1_000" are text, not Boolean or number.

  JSON is valid YAML, so a .json file loads the same way (strict JSON for a .json extension); ConvertJsonFile writes
  an existing JSON config out as YAML once, for the move from JSON to YAML.

  Secrets: a config file holds no secrets. A string value "${name}" (whole or within a text) is replaced by the
  secret "name" when a file is read with LoadDocument or LoadFromFile. The secrets come from "secrets.txt" next to
  the config file, or from the file named by the top-level key "secrets:" (relative to the config's folder); that
  key is removed before mapping. The secrets file has "name: value" lines; empty lines and lines starting with "#"
  are skipped, a name may occur once. "$${" stands for a literal "${". A secret that is not there, a named secrets
  file that does not exist, or a placeholder without any secrets file raises EConfigError with the path. ParseFile,
  ParseText and ConvertJsonFile never resolve secrets, so a conversion cannot write them into the YAML; SaveToFile
  writes the values an object holds, so do not save an object that was loaded with secrets. The error for a value
  that came from a secret shows '***' instead of the value (LoadDocument marks such nodes with the tag !secret).
  The converter registry is global (RegisterType at start-up, e.g. in an initialization section) and thread-safe;
  loading and saving keep no other state. *)

interface

uses
  System.SysUtils,
  System.Rtti,
  System.TypInfo,
  System.JSON,
  System.Generics.Collections,
  VSoft.YAML;

type
  /// <summary>The YAML key of a property, instead of the property name with a lower-case first letter.</summary>
  ConfigKeyAttribute = class(TCustomAttribute)
  strict private
    FName: string;
  public
    constructor Create(const AName: string);
    property Name: string read FName;
  end;

  /// <summary>The key must be present in the file.</summary>
  ConfigRequiredAttribute = class(TCustomAttribute);

  /// <summary>The property is not read or written.</summary>
  ConfigIgnoreAttribute = class(TCustomAttribute);

  /// <summary>Comment lines written above the key by SaveToString/SaveToFile (sample configs). Lines are separated
  /// by '|'.</summary>
  ConfigCommentAttribute = class(TCustomAttribute)
  strict private
    FText: string;
  public
    constructor Create(const AText: string);
    property Text: string read FText;
  end;

  /// <summary>On a class: keys without a property are ignored instead of an error.</summary>
  ConfigAllowUnknownAttribute = class(TCustomAttribute);

  /// <summary>The config is invalid. Path is where (a file name for a parse error).</summary>
  EConfigError = class(Exception)
  strict private
    FPath: string;
  public
    constructor Create(const APath, AMessage: string);
    property Path: string read FPath;
  end;

  /// <summary>Turns the literal text of a scalar into a value of the registered type; False = invalid.</summary>
  TConfigFromText = reference to function(const AText: string; out AValue: TValue): Boolean;
  /// <summary>Turns a value of the registered type into its text.</summary>
  TConfigToText = reference to function(const AValue: TValue): string;

  /// <summary>Reads and writes objects as YAML.</summary>
  TConfig = class
  public
    /// <summary>Reads and writes ATypeInfo (a record such as a decimal amount) through text. AWriteAsNumber: the
    /// text is written as a plain number instead of a string.</summary>
    class procedure RegisterType(const ATypeInfo: PTypeInfo; const AFromText: TConfigFromText;
      const AToText: TConfigToText; const AWriteAsNumber: Boolean = False); static;
    /// <summary>Parser options of the reader: YAML 1.2 core schema, duplicate keys are an error.</summary>
    class function ParserOptions: IYAMLParserOptions; static;
    /// <summary>Parses AText; a syntax error raises EConfigError with ASource as its path.</summary>
    class function ParseText(const AText: string; const ASource: string = ''): IYAMLDocument; static;
    /// <summary>Parses a UTF-8 file (strict JSON for a .json extension). Secrets stay as placeholders.</summary>
    class function ParseFile(const AFileName: string): IYAMLDocument; static;
    /// <summary>Parses a config file and replaces the "${name}" placeholders by the secrets from its secrets file
    /// (see the unit header); the top-level key "secrets" is removed.</summary>
    class function LoadDocument(const AFileName: string): IYAMLDocument; static;
    /// <summary>Reads a secrets file ("name: value" lines) into ASecrets.</summary>
    class procedure ReadSecretsFile(const AFileName: string; const ASecrets: TDictionary<string, string>); static;
    /// <summary>Loads the mapping ANode into ATarget; APath prefixes the paths in errors.</summary>
    class procedure Load(const ANode: IYAMLValue; const ATarget: TObject; const APath: string = ''); static;
    /// <summary>Loads YAML (or JSON) text into ATarget.</summary>
    class procedure LoadFromString(const AText: string; const ATarget: TObject); static;
    /// <summary>Loads a YAML (or JSON) file into ATarget.</summary>
    class procedure LoadFromFile(const AFileName: string; const ATarget: TObject); static;
    /// <summary>ASource as a YAML document (with the [ConfigComment] comments).</summary>
    class function ToDocument(const ASource: TObject): IYAMLDocument; static;
    /// <summary>ASource as YAML text.</summary>
    class function SaveToString(const ASource: TObject): string; static;
    /// <summary>Writes ASource as YAML, atomically (TAtomicFile).</summary>
    class procedure SaveToFile(const AFileName: string; const ASource: TObject); static;
    /// <summary>ANode as System.JSON (numbers keep their text); the caller frees the result.</summary>
    class function ToJson(const ANode: IYAMLValue): TJSONValue; static;
    /// <summary>Writes the JSON file AJsonFile as the YAML file AYamlFile (atomically).</summary>
    class procedure ConvertJsonFile(const AJsonFile, AYamlFile: string); static;
  end;

implementation

uses
  System.SyncObjs,
  System.IOUtils,
  mvr.Core.Files,
  mvr.Core.Lang,
  mvr.Core.Time;

resourcestring
  rsUnknownKey = 'onbekende sleutel';
  rsMissingKey = 'verplichte sleutel ontbreekt';
  rsExpectedMapping = 'verwacht een sectie (sleutels met waarden)';
  rsExpectedSequence = 'verwacht een lijst';
  rsExpectedScalar = 'verwacht een enkele waarde';
  rsInvalidValue = 'ongeldige waarde "%s" (verwacht: %s)';
  rsUnknownEnum = 'onbekende waarde "%s" (mogelijk: %s)';
  rsOutOfRange = 'waarde %s valt buiten %s..%s';
  rsNoInstance = 'object van %s.%s ontbreekt; maak het aan in de constructor';
  rsUnsupportedType = 'type %s van %s.%s wordt niet ondersteund';
  rsNoConstructor = 'klasse %s heeft geen constructor Create zonder parameters';
  rsNoTarget = 'geen object om in te laden';
  rsNotJson = 'kan niet naar JSON omzetten';
  rsKindInteger = 'een geheel getal';
  rsKindBoolean = 'true of false';
  rsKindNumber = 'een getal';
  rsKindDateTime = 'een datum en tijd (ISO 8601)';
  rsSecretUnknown = 'geheim "%s" staat niet in %s';
  rsSecretsMissing = 'geheimenbestand %s bestaat niet';
  rsSecretsNone = 'geheim "%s" gevraagd, maar er is geen geheimenbestand (%s)';
  rsSecretsLine = 'regel %d: verwacht "naam: waarde"';
  rsSecretsDouble = 'regel %d: geheim "%s" staat er al';
  rsSecretUnclosed = '"${" zonder "}"';
  rsSecretsKey = 'verwacht de naam van het geheimenbestand';

const
  scRootPath = '/';
  scJsonExtension = '.json';
  scListAdd = 'Add';
  scListClear = 'Clear';
  scListCount = 'Count';
  scListItems = 'Items';
  scConstructorName = 'Create';
  scCommentSeparator = '|';
  scNameSeparator = ', ';
  scSecretsKey = 'secrets';
  scSecretsFileName = 'secrets.txt';
  scSecretOpen = '${';
  scSecretEscape = '$${';
  scSecretClose = '}';
  scSecretSeparator = ':';
  scSecretComment = '#';
  scSecretTag = '!secret';
  scSecretShown = '***';
  cSingleDigits = 7;
  cSingleExactDigits = 9;
  cDoubleDigits = 15;
  cDoubleMaxDigits = 18;

type
  TConfigConverter = record
    FromText: TConfigFromText;
    ToText: TConfigToText;
    WriteAsNumber: Boolean;
  end;

  /// <summary>A mapped property.</summary>
  TMappedProperty = record
    Prop: TRttiProperty;
    Key: string;
    IsRequired: Boolean;
    Comments: TArray<string>;
  end;

  TListInfo = record
    Add: TRttiMethod;
    Clear: TRttiMethod;
    Count: TRttiProperty;
    Items: TRttiIndexedProperty;
    ItemType: TRttiType;
  end;

var
  GConverterLock: TCriticalSection;
  GConverters: TDictionary<PTypeInfo, TConfigConverter>;

{ helpers }

function ChildPath(const APath, AKey: string): string;
begin
  if (APath = '') or (APath = scRootPath) then
  begin
    Result := AKey;
  end
  else
  begin
    Result := APath + '.' + AKey;
  end;
end;

function ItemPath(const APath: string; const AIndex: Integer): string;
begin
  Result := APath + '[' + IntToStr(AIndex) + ']';
end;

function ShownPath(const APath: string): string;
begin
  Result := APath;
  if Result = '' then
  begin
    Result := scRootPath;
  end;
end;

procedure Fail(const APath, AMessage: string);
begin
  raise EConfigError.Create(ShownPath(APath), AMessage);
end;

function TryFindConverter(const ATypeInfo: PTypeInfo; out AConverter: TConfigConverter): Boolean;
begin
  GConverterLock.Enter;
  try
    Result := GConverters.TryGetValue(ATypeInfo, AConverter);
  finally
    GConverterLock.Leave;
  end;
end;

function DefaultKey(const AName: string): string;
begin
  Result := AName;
  if Result <> '' then
  begin
    Result[1] := LowerCase(Result[1])[1];
  end;
end;

function HasAttribute(const AObject: TRttiObject; const AClass: TClass): Boolean;
var
  lAttribute: TCustomAttribute;
begin
  Result := False;
  for lAttribute in AObject.GetAttributes do
  begin
    if lAttribute is AClass then
    begin
      exit(True);
    end;
  end;
end;

function IsCollection(const ANode: IYAMLValue): Boolean;
begin
  Result := ANode.IsMapping or ANode.IsSequence or ANode.IsSet;
end;

function IsDecimalInteger(const AText: string): Boolean;
var
  i: Integer;
  lStart: Integer;
begin
  lStart := 1;
  if (AText <> '') and (AText[1] = '-') then
  begin
    lStart := 2;
  end;
  Result := Length(AText) >= lStart;
  for i := lStart to Length(AText) do
  begin
    if not CharInSet(AText[i], ['0'..'9']) then
    begin
      exit(False);
    end;
  end;
end;

/// The class chain from TObject's first descendant down to AType, so properties come in declaration order.
function ClassChain(const AType: TRttiInstanceType): TArray<TRttiInstanceType>;
var
  lType: TRttiInstanceType;
begin
  Result := nil;
  lType := AType;
  while lType <> nil do
  begin
    Result := [lType] + Result;
    lType := lType.BaseType;
  end;
end;

function TryGetListInfo(const AType: TRttiType; out AInfo: TListInfo): Boolean;
var
  lMethod: TRttiMethod;
begin
  AInfo := Default(TListInfo);
  AInfo.Clear := AType.GetMethod(scListClear);
  AInfo.Count := AType.GetProperty(scListCount);
  AInfo.Items := AType.GetIndexedProperty(scListItems);
  for lMethod in AType.GetMethods(scListAdd) do
  begin
    if Length(lMethod.GetParameters) = 1 then
    begin
      AInfo.Add := lMethod;
      AInfo.ItemType := lMethod.GetParameters[0].ParamType;
      break;
    end;
  end;
  Result := (AInfo.Clear <> nil) and (AInfo.Count <> nil) and (AInfo.Items <> nil) and (AInfo.Add <> nil)
    and (AInfo.ItemType <> nil);
end;

function MappedProperties(const AType: TRttiInstanceType): TArray<TMappedProperty>;
var
  lClass: TRttiInstanceType;
  lProp: TRttiProperty;
  lAttribute: TCustomAttribute;
  lMapped: TMappedProperty;
  lIsObject: Boolean;
begin
  Result := nil;
  for lClass in ClassChain(AType) do
  begin
    for lProp in lClass.GetDeclaredProperties do
    begin
      if not (lProp.Visibility in [mvPublic, mvPublished]) or not lProp.IsReadable
        or HasAttribute(lProp, ConfigIgnoreAttribute) or (lProp.PropertyType = nil) then
      begin
        continue;
      end;
      lIsObject := lProp.PropertyType is TRttiInstanceType;
      if not lProp.IsWritable and not lIsObject then
      begin
        continue;
      end;
      lMapped := Default(TMappedProperty);
      lMapped.Prop := lProp;
      lMapped.Key := DefaultKey(lProp.Name);
      for lAttribute in lProp.GetAttributes do
      begin
        if lAttribute is ConfigKeyAttribute then
        begin
          lMapped.Key := ConfigKeyAttribute(lAttribute).Name;
        end
        else if lAttribute is ConfigRequiredAttribute then
        begin
          lMapped.IsRequired := True;
        end
        else if lAttribute is ConfigCommentAttribute then
        begin
          lMapped.Comments := ConfigCommentAttribute(lAttribute).Text.Split([scCommentSeparator]);
        end;
      end;
      Result := Result + [lMapped];
    end;
  end;
end;

function CreateInstance(const AType: TRttiInstanceType; const APath: string): TObject;
var
  lClass: TRttiInstanceType;
  lMethod: TRttiMethod;
  lHasCreate: Boolean;
begin
  // The most derived class that declares a Create decides: its parameterless Create, or none at all (an inherited
  // TObject.Create would skip that class's own initialisation).
  lClass := AType;
  while lClass <> nil do
  begin
    lHasCreate := False;
    for lMethod in lClass.GetDeclaredMethods do
    begin
      if lMethod.IsConstructor and SameText(lMethod.Name, scConstructorName) then
      begin
        lHasCreate := True;
        if Length(lMethod.GetParameters) = 0 then
        begin
          exit(lMethod.Invoke(AType.MetaclassType, []).AsObject);
        end;
      end;
    end;
    if lHasCreate then
    begin
      break;
    end;
    lClass := lClass.BaseType;
  end;
  Fail(APath, Format(_(rsNoConstructor), [AType.Name]));
  Result := nil;
end;

// The value for an error message: a secret must not end up in a log.
function ShownValue(const ANode: IYAMLValue): string;
begin
  if ANode.Tag = scSecretTag then
  begin
    Result := scSecretShown;
  end
  else
  begin
    Result := ANode.RawValue;
  end;
end;

function IsUInt64Type(const AType: TRttiType): Boolean;
begin
  // Its limits come as Int64: 0 and -1.
  Result := (AType is TRttiInt64Type) and (TRttiInt64Type(AType).MinValue = 0)
    and (TRttiInt64Type(AType).MaxValue = -1);
end;

function ReadScalar(const ANode: IYAMLValue; const AType: TRttiType; const APath: string): TValue;
var
  lConverter: TConfigConverter;
  lText: string;
  lNames: TArray<string>;
  lInt: Int64;
  lUInt: UInt64;
  lMin: Int64;
  lMax: Int64;
  lFloat: Extended;
  lCurrency: Currency;
  lDate: TDateTime;
  i: Integer;
begin
  if IsCollection(ANode) then
  begin
    Fail(APath, _(rsExpectedScalar));
  end;
  lText := ANode.RawValue;
  if TryFindConverter(AType.Handle, lConverter) then
  begin
    if ANode.IsNull or not lConverter.FromText(lText, Result) then
    begin
      Fail(APath, Format(_(rsInvalidValue), [ShownValue(ANode), AType.Name]));
    end;
    exit;
  end;
  case AType.TypeKind of
    tkUString, tkWString:
      begin
        if ANode.IsNull then
        begin
          Result := TValue.From<string>('');
        end
        else
        begin
          Result := TValue.From<string>(ANode.AsString);
        end;
      end;
    tkInteger, tkInt64:
      begin
        if IsUInt64Type(AType) and ANode.IsNumeric and IsDecimalInteger(lText) then
        begin
          if lText.StartsWith('-') or not TryStrToUInt64(lText, lUInt) then
          begin
            Fail(APath, Format(_(rsOutOfRange), [lText, '0', UIntToStr(High(UInt64))]));
          end;
          TValue.Make(@lUInt, AType.Handle, Result);
          exit;
        end;
        if not ANode.IsInteger or not IsDecimalInteger(lText) or not TryStrToInt64(lText, lInt) then
        begin
          Fail(APath, Format(_(rsInvalidValue), [ShownValue(ANode), _(rsKindInteger)]));
        end;
        if AType.TypeKind = tkInt64 then
        begin
          lMin := TRttiInt64Type(AType).MinValue;
          lMax := TRttiInt64Type(AType).MaxValue;
        end
        else if TRttiOrdinalType(AType).OrdType = otULong then
        begin
          lMin := 0;
          lMax := High(Cardinal);
        end
        else
        begin
          lMin := TRttiOrdinalType(AType).MinValue;
          lMax := TRttiOrdinalType(AType).MaxValue;
        end;
        if (lInt < lMin) or (lInt > lMax) then
        begin
          Fail(APath, Format(_(rsOutOfRange), [lText, IntToStr(lMin), IntToStr(lMax)]));
        end;
        TValue.Make(@lInt, AType.Handle, Result);
      end;
    tkEnumeration:
      begin
        if AType.Handle = TypeInfo(Boolean) then
        begin
          if not ANode.IsBoolean then
          begin
            Fail(APath, Format(_(rsInvalidValue), [ShownValue(ANode), _(rsKindBoolean)]));
          end;
          exit(TValue.From<Boolean>(ANode.AsBoolean));
        end;
        lNames := TRttiEnumerationType(AType).GetNames;
        for i := 0 to High(lNames) do
        begin
          if not ANode.IsNull and SameText(lNames[i], lText) then
          begin
            exit(TValue.FromOrdinal(AType.Handle, TRttiEnumerationType(AType).MinValue + i));
          end;
        end;
        Fail(APath, Format(_(rsUnknownEnum), [ShownValue(ANode), string.Join(scNameSeparator, lNames)]));
      end;
    tkFloat:
      begin
        if AType.Handle = TypeInfo(TDateTime) then
        begin
          if ANode.IsNull or not TryIso8601ToUtc(lText, lDate) then
          begin
            Fail(APath, Format(_(rsInvalidValue), [ShownValue(ANode), _(rsKindDateTime)]));
          end;
          exit(TValue.From<TDateTime>(lDate));
        end;
        if TRttiFloatType(AType).FloatType = ftCurr then
        begin
          if ANode.IsNull or not ANode.IsNumeric or not TryStrToCurr(lText, lCurrency, TFormatSettings.Invariant) then
          begin
            Fail(APath, Format(_(rsInvalidValue), [ShownValue(ANode), _(rsKindNumber)]));
          end;
          exit(TValue.From<Currency>(lCurrency));
        end;
        if ANode.IsNull or not ANode.IsNumeric or not TryStrToFloat(lText, lFloat, TFormatSettings.Invariant) then
        begin
          Fail(APath, Format(_(rsInvalidValue), [ShownValue(ANode), _(rsKindNumber)]));
        end;
        case TRttiFloatType(AType).FloatType of
          ftSingle:
            Result := TValue.From<Single>(lFloat);
          ftDouble:
            Result := TValue.From<Double>(lFloat);
        else
          Result := TValue.From<Extended>(lFloat);
        end;
      end;
  else
    Fail(APath, Format(_(rsUnsupportedType), [AType.Name, ShownPath(APath), '']));
  end;
end;

function IsObjectType(const AType: TRttiType): Boolean;
var
  lConverter: TConfigConverter;
begin
  Result := (AType is TRttiInstanceType) and not TryFindConverter(AType.Handle, lConverter);
end;

procedure LoadObject(const ANode: IYAMLValue; const ATarget: TObject; const APath: string); forward;

function NewItem(const ANode: IYAMLValue; const AType: TRttiType; const APath: string): TValue;
var
  lObject: TObject;
begin
  if IsObjectType(AType) then
  begin
    lObject := CreateInstance(TRttiInstanceType(AType), APath);
    try
      LoadObject(ANode, lObject, APath);
    except
      lObject.Free;
      raise;
    end;
    Result := TValue.From<TObject>(lObject).Cast(AType.Handle);
  end
  else
  begin
    Result := ReadScalar(ANode, AType, APath);
  end;
end;

procedure LoadList(const ANode: IYAMLValue; const AList: TObject; const AInfo: TListInfo; const APath: string);
var
  lSequence: IYAMLSequence;
  lItem: TValue;
  i: Integer;
begin
  AInfo.Clear.Invoke(AList, []);
  if ANode.IsNull then
  begin
    exit;
  end;
  if not ANode.IsSequence then
  begin
    Fail(APath, _(rsExpectedSequence));
  end;
  lSequence := ANode.AsSequence;
  for i := 0 to lSequence.Count - 1 do
  begin
    lItem := NewItem(lSequence.Items[i], AInfo.ItemType, ItemPath(APath, i));
    try
      AInfo.Add.Invoke(AList, [lItem]);
    except
      if lItem.IsObject then
      begin
        lItem.AsObject.Free;
      end;
      raise;
    end;
  end;
end;

function ReadArray(const ANode: IYAMLValue; const AType: TRttiDynamicArrayType; const APath: string): TValue;
var
  lSequence: IYAMLSequence;
  lValues: TArray<TValue>;
  i: Integer;
begin
  lValues := nil;
  if not ANode.IsNull then
  begin
    if not ANode.IsSequence then
    begin
      Fail(APath, _(rsExpectedSequence));
    end;
    lSequence := ANode.AsSequence;
    SetLength(lValues, lSequence.Count);
    for i := 0 to lSequence.Count - 1 do
    begin
      lValues[i] := ReadScalar(lSequence.Items[i], AType.ElementType, ItemPath(APath, i));
    end;
  end;
  Result := TValue.FromArray(AType.Handle, lValues);
end;

procedure LoadProperty(const ANode: IYAMLValue; const ATarget: TObject; const AMapped: TMappedProperty;
  const APath: string);
var
  lType: TRttiType;
  lObject: TObject;
  lList: TListInfo;
  lConverter: TConfigConverter;
begin
  lType := AMapped.Prop.PropertyType;
  if IsObjectType(lType) then
  begin
    lObject := AMapped.Prop.GetValue(ATarget).AsObject;
    if lObject = nil then
    begin
      Fail(APath, Format(_(rsNoInstance), [ATarget.ClassName, AMapped.Prop.Name]));
    end;
    if TryGetListInfo(lType, lList) then
    begin
      LoadList(ANode, lObject, lList, APath);
    end
    else
    begin
      LoadObject(ANode, lObject, APath);
    end;
  end
  else if lType is TRttiDynamicArrayType then
  begin
    AMapped.Prop.SetValue(ATarget, ReadArray(ANode, TRttiDynamicArrayType(lType), APath));
  end
  else if lType.Handle = TypeInfo(IYAMLValue) then
  begin
    AMapped.Prop.SetValue(ATarget, TValue.From<IYAMLValue>(ANode.Clone));
  end
  else
  begin
    if not (lType.TypeKind in [tkUString, tkWString, tkInteger, tkInt64, tkEnumeration, tkFloat])
      and not TryFindConverter(lType.Handle, lConverter) then
    begin
      Fail(APath, Format(_(rsUnsupportedType), [lType.Name, ATarget.ClassName, AMapped.Prop.Name]));
    end;
    AMapped.Prop.SetValue(ATarget, ReadScalar(ANode, lType, APath));
  end;
end;

procedure LoadObject(const ANode: IYAMLValue; const ATarget: TObject; const APath: string);
var
  lContext: TRttiContext;
  lType: TRttiInstanceType;
  lProps: TArray<TMappedProperty>;
  lMapping: IYAMLMapping;
  lValue: IYAMLValue;
  lKey: string;
  lFound: Boolean;
  i: Integer;
  j: Integer;
begin
  if ATarget = nil then
  begin
    Fail(APath, _(rsNoTarget));
  end;
  if (ANode = nil) or not ANode.IsMapping then
  begin
    // An empty file or an empty section ("section:") counts as a section without keys.
    if (ANode <> nil) and ANode.IsNull then
    begin
      lMapping := nil;
    end
    else
    begin
      Fail(APath, _(rsExpectedMapping));
    end;
  end
  else
  begin
    lMapping := ANode.AsMapping;
  end;
  lContext := TRttiContext.Create;
  lType := lContext.GetType(ATarget.ClassType) as TRttiInstanceType;
  lProps := MappedProperties(lType);
  if (lMapping <> nil) and not HasAttribute(lType, ConfigAllowUnknownAttribute) then
  begin
    for i := 0 to lMapping.Count - 1 do
    begin
      lKey := lMapping.Keys[i];
      lFound := False;
      for j := 0 to High(lProps) do
      begin
        if lProps[j].Key = lKey then
        begin
          lFound := True;
          break;
        end;
      end;
      if not lFound then
      begin
        Fail(ChildPath(APath, lKey), _(rsUnknownKey));
      end;
    end;
  end;
  for i := 0 to High(lProps) do
  begin
    if (lMapping <> nil) and lMapping.TryGetValue(lProps[i].Key, lValue) then
    begin
      LoadProperty(lValue, ATarget, lProps[i], ChildPath(APath, lProps[i].Key));
    end
    else if lProps[i].IsRequired then
    begin
      Fail(ChildPath(APath, lProps[i].Key), _(rsMissingKey));
    end;
  end;
end;

{ writing }

type
  /// <summary>Where a written value goes: a key of a mapping, or the end of a sequence.</summary>
  TTarget = record
    Mapping: IYAMLMapping;
    Sequence: IYAMLSequence;
    Key: string;
    function PutText(const AText: string): IYAMLValue;
    function PutNumber(const AText: string): IYAMLValue;
    function PutBoolean(const AValue: Boolean): IYAMLValue;
    function PutMapping: IYAMLMapping;
    function PutSequence: IYAMLSequence;
    procedure PutNode(const ANode: IYAMLValue);
  end;

function ToKey(const AMapping: IYAMLMapping; const AKey: string): TTarget;
begin
  Result := Default(TTarget);
  Result.Mapping := AMapping;
  Result.Key := AKey;
end;

function ToEnd(const ASequence: IYAMLSequence): TTarget;
begin
  Result := Default(TTarget);
  Result.Sequence := ASequence;
end;

function TTarget.PutText(const AText: string): IYAMLValue;
begin
  if Mapping <> nil then
  begin
    Result := Mapping.AddOrSetValue(Key, AText);
  end
  else
  begin
    Result := Sequence.AddValue(AText);
  end;
end;

function TTarget.PutNumber(const AText: string): IYAMLValue;
begin
  if Mapping <> nil then
  begin
    Result := Mapping.AddOrSetNumber(Key, AText);
  end
  else
  begin
    Result := Sequence.AddNumber(AText);
  end;
end;

function TTarget.PutBoolean(const AValue: Boolean): IYAMLValue;
begin
  if Mapping <> nil then
  begin
    Result := Mapping.AddOrSetValue(Key, AValue);
  end
  else
  begin
    Result := Sequence.AddValue(AValue);
  end;
end;

function TTarget.PutMapping: IYAMLMapping;
begin
  if Mapping <> nil then
  begin
    Result := Mapping.AddOrSetMapping(Key);
  end
  else
  begin
    Result := Sequence.AddMapping;
  end;
end;

function TTarget.PutSequence: IYAMLSequence;
begin
  if Mapping <> nil then
  begin
    Result := Mapping.AddOrSetSequence(Key);
  end
  else
  begin
    Result := Sequence.AddSequence;
  end;
end;

procedure TTarget.PutNode(const ANode: IYAMLValue);
begin
  if Mapping <> nil then
  begin
    Mapping.AddOrSetValue(Key, ANode);
  end
  else
  begin
    Sequence.AddValue(ANode);
  end;
end;

procedure WriteObject(const AMapping: IYAMLMapping; const ASource: TObject); forward;

// The short notation when it reads back as the same value (0.1), else all digits it needs.
function FloatText(const AValue: TValue; const AType: TRttiFloatType): string;
var
  lSingle: Single;
  lSingleBack: Single;
  lDouble: Double;
  lDoubleBack: Double;
  i: Integer;
begin
  case AType.FloatType of
    ftSingle:
      begin
        lSingle := AValue.AsExtended;
        Result := FloatToStrF(lSingle, ffGeneral, cSingleDigits, 0, TFormatSettings.Invariant);
        if not TryStrToFloat(Result, lSingleBack, TFormatSettings.Invariant) or (lSingleBack <> lSingle) then
        begin
          Result := FloatToStrF(lSingle, ffGeneral, cSingleExactDigits, 0, TFormatSettings.Invariant);
        end;
      end;
    ftDouble:
      begin
        lDouble := AValue.AsExtended;
        // 17 digits identify a Double, but the Win64 RTL does not always read them back exactly: take the first
        // notation that does. Without one the last bit can differ after reading on Win64.
        for i := cDoubleDigits to cDoubleMaxDigits do
        begin
          Result := FloatToStrF(lDouble, ffGeneral, i, 0, TFormatSettings.Invariant);
          if TryStrToFloat(Result, lDoubleBack, TFormatSettings.Invariant) and (lDoubleBack = lDouble) then
          begin
            break;
          end;
        end;
      end;
  else
    Result := FloatToStr(AValue.AsExtended, TFormatSettings.Invariant);
  end;
end;

function WriteScalar(const ATarget: TTarget; const AValue: TValue; const AType: TRttiType): IYAMLValue;
var
  lConverter: TConfigConverter;
begin
  if TryFindConverter(AType.Handle, lConverter) then
  begin
    if lConverter.WriteAsNumber then
    begin
      exit(ATarget.PutNumber(lConverter.ToText(AValue)));
    end;
    exit(ATarget.PutText(lConverter.ToText(AValue)));
  end;
  case AType.TypeKind of
    tkInteger, tkInt64:
      if IsUInt64Type(AType) then
      begin
        Result := ATarget.PutNumber(UIntToStr(UInt64(AValue.AsOrdinal)));
      end
      else
      begin
        Result := ATarget.PutNumber(IntToStr(AValue.AsOrdinal));
      end;
    tkEnumeration:
      if AType.Handle = TypeInfo(Boolean) then
      begin
        Result := ATarget.PutBoolean(AValue.AsBoolean);
      end
      else
      begin
        Result := ATarget.PutText(GetEnumName(AType.Handle, AValue.AsOrdinal));
      end;
    tkFloat:
      if AType.Handle = TypeInfo(TDateTime) then
      begin
        Result := ATarget.PutText(ToIso8601Utc(AValue.AsType<TDateTime>));
      end
      else if TRttiFloatType(AType).FloatType = ftCurr then
      begin
        Result := ATarget.PutNumber(CurrToStr(AValue.AsCurrency, TFormatSettings.Invariant));
      end
      else
      begin
        Result := ATarget.PutNumber(FloatText(AValue, TRttiFloatType(AType)));
      end;
  else
    Result := ATarget.PutText(AValue.AsString);
  end;
end;

function WriteValue(const ATarget: TTarget; const AValue: TValue; const AType: TRttiType): IYAMLValue;
var
  lList: TListInfo;
  lObject: TObject;
  lSequence: IYAMLSequence;
  lMapping: IYAMLMapping;
  lNode: IYAMLValue;
  lCount: Integer;
  i: Integer;
begin
  Result := nil;
  if IsObjectType(AType) then
  begin
    lObject := AValue.AsObject;
    if lObject = nil then
    begin
      exit;
    end;
    if TryGetListInfo(AType, lList) then
    begin
      lSequence := ATarget.PutSequence;
      lCount := lList.Count.GetValue(lObject).AsInteger;
      for i := 0 to lCount - 1 do
      begin
        WriteValue(ToEnd(lSequence), lList.Items.GetValue(lObject, [i]), lList.ItemType);
      end;
      Result := lSequence;
    end
    else
    begin
      lMapping := ATarget.PutMapping;
      WriteObject(lMapping, lObject);
      Result := lMapping;
    end;
  end
  else if AType is TRttiDynamicArrayType then
  begin
    lSequence := ATarget.PutSequence;
    for i := 0 to AValue.GetArrayLength - 1 do
    begin
      WriteScalar(ToEnd(lSequence), AValue.GetArrayElement(i), TRttiDynamicArrayType(AType).ElementType);
    end;
    Result := lSequence;
  end
  else if AType.Handle = TypeInfo(IYAMLValue) then
  begin
    lNode := AValue.AsType<IYAMLValue>;
    if lNode <> nil then
    begin
      lNode := lNode.Clone;
      ATarget.PutNode(lNode);
      Result := lNode;
    end;
  end
  else
  begin
    Result := WriteScalar(ATarget, AValue, AType);
  end;
end;

procedure WriteObject(const AMapping: IYAMLMapping; const ASource: TObject);
var
  lContext: TRttiContext;
  lMapped: TMappedProperty;
  lNode: IYAMLValue;
begin
  lContext := TRttiContext.Create;
  for lMapped in MappedProperties(lContext.GetType(ASource.ClassType) as TRttiInstanceType) do
  begin
    lNode := WriteValue(ToKey(AMapping, lMapped.Key), lMapped.Prop.GetValue(ASource), lMapped.Prop.PropertyType);
    if (lNode <> nil) and (Length(lMapped.Comments) > 0) then
    begin
      lNode.Comments := lMapped.Comments;
    end;
  end;
end;

{ ConfigKeyAttribute }

constructor ConfigKeyAttribute.Create(const AName: string);
begin
  inherited Create;
  FName := AName;
end;

{ ConfigCommentAttribute }

constructor ConfigCommentAttribute.Create(const AText: string);
begin
  inherited Create;
  FText := AText;
end;

{ EConfigError }

constructor EConfigError.Create(const APath, AMessage: string);
begin
  inherited Create(APath + ': ' + AMessage);
  FPath := APath;
end;

type
  /// <summary>The secrets of one config file, read on first use.</summary>
  TSecretSource = class
  strict private
    FFileName: string;
    FRequired: Boolean;
    FSecrets: TDictionary<string, string>;
    FLoaded: Boolean;
  public
    constructor Create(const AFileName: string; const ARequired: Boolean);
    destructor Destroy; override;
    function Lookup(const AName, APath: string): string;
  end;

constructor TSecretSource.Create(const AFileName: string; const ARequired: Boolean);
begin
  inherited Create;
  FFileName := AFileName;
  FRequired := ARequired;
  FSecrets := TDictionary<string, string>.Create;
  if FRequired then
  begin
    // A named secrets file must exist, also when nothing refers to it yet.
    if not FileExists(FFileName) then
    begin
      raise EConfigError.Create(scSecretsKey, Format(_(rsSecretsMissing), [FFileName]));
    end;
  end;
end;

destructor TSecretSource.Destroy;
begin
  FSecrets.Free;
  inherited;
end;

function TSecretSource.Lookup(const AName, APath: string): string;
begin
  if not FLoaded then
  begin
    if FileExists(FFileName) then
    begin
      TConfig.ReadSecretsFile(FFileName, FSecrets);
    end
    else
    begin
      raise EConfigError.Create(ShownPath(APath), Format(_(rsSecretsNone), [AName, FFileName]));
    end;
    FLoaded := True;
  end;
  if not FSecrets.TryGetValue(AName, Result) then
  begin
    raise EConfigError.Create(ShownPath(APath), Format(_(rsSecretUnknown), [AName, FFileName]));
  end;
end;

function ResolveText(const AText, APath: string; const ASource: TSecretSource): string;
var
  lPos: Integer;
  lClose: Integer;
begin
  Result := '';
  lPos := 1;
  while lPos <= Length(AText) do
  begin
    if Copy(AText, lPos, Length(scSecretEscape)) = scSecretEscape then
    begin
      Result := Result + scSecretOpen;
      Inc(lPos, Length(scSecretEscape));
    end
    else if Copy(AText, lPos, Length(scSecretOpen)) = scSecretOpen then
    begin
      lClose := Pos(scSecretClose, AText, lPos + Length(scSecretOpen));
      if lClose = 0 then
      begin
        raise EConfigError.Create(ShownPath(APath), _(rsSecretUnclosed));
      end;
      Result := Result + ASource.Lookup(Trim(Copy(AText, lPos + Length(scSecretOpen),
        lClose - lPos - Length(scSecretOpen))), APath);
      lPos := lClose + 1;
    end
    else
    begin
      Result := Result + AText[lPos];
      Inc(lPos);
    end;
  end;
end;

function NeedsResolving(const ANode: IYAMLValue): Boolean;
begin
  Result := ANode.IsScalar and ANode.IsString and (Pos('$', ANode.AsString) > 0);
end;

procedure ResolveNode(const ANode: IYAMLValue; const APath: string; const ASource: TSecretSource);
var
  lMapping: IYAMLMapping;
  lSequence: IYAMLSequence;
  lKey: string;
  lValue: IYAMLValue;
  i: Integer;
begin
  if ANode.IsMapping then
  begin
    lMapping := ANode.AsMapping;
    for i := 0 to lMapping.Count - 1 do
    begin
      lKey := lMapping.Keys[i];
      lValue := lMapping.Items[lKey];
      if NeedsResolving(lValue) then
      begin
        lMapping.AddOrSetValue(lKey, ResolveText(lValue.AsString, ChildPath(APath, lKey), ASource)).SetTag(scSecretTag);
      end
      else
      begin
        ResolveNode(lValue, ChildPath(APath, lKey), ASource);
      end;
    end;
  end
  else if ANode.IsSequence then
  begin
    lSequence := ANode.AsSequence;
    for i := 0 to lSequence.Count - 1 do
    begin
      lValue := lSequence.Items[i];
      if NeedsResolving(lValue) then
      begin
        lSequence.Delete(i);
        lSequence.InsertValue(i, ResolveText(lValue.AsString, ItemPath(APath, i), ASource));
        lSequence.Items[i].SetTag(scSecretTag);
      end
      else
      begin
        ResolveNode(lValue, ItemPath(APath, i), ASource);
      end;
    end;
  end;
end;

// A file that is not UTF-8 is a config error with the file name, like any other unreadable content.
function ReadConfigText(const AFileName: string): string;
begin
  try
    Result := TAtomicFile.ReadText(AFileName);
  except
    on E: EEncodingError do
    begin
      raise EConfigError.Create(AFileName, E.Message);
    end;
  end;
end;

{ TConfig }

class procedure TConfig.RegisterType(const ATypeInfo: PTypeInfo; const AFromText: TConfigFromText;
  const AToText: TConfigToText; const AWriteAsNumber: Boolean);
var
  lConverter: TConfigConverter;
begin
  lConverter.FromText := AFromText;
  lConverter.ToText := AToText;
  lConverter.WriteAsNumber := AWriteAsNumber;
  GConverterLock.Enter;
  try
    GConverters.AddOrSetValue(ATypeInfo, lConverter);
  finally
    GConverterLock.Leave;
  end;
end;

class function TConfig.ParserOptions: IYAMLParserOptions;
begin
  Result := TYAML.CreateParserOptions;
  Result.YAML11Compatibility := False;
  Result.DuplicateKeyBehavior := TYAMLDuplicateKeyBehavior.dkError;
end;

class function TConfig.ParseText(const AText, ASource: string): IYAMLDocument;
begin
  try
    Result := TYAML.LoadFromString(AText, ParserOptions);
  except
    on E: EYAMLParseException do
    begin
      raise EConfigError.Create(ShownPath(ASource), E.Message);
    end;
  end;
end;

class function TConfig.ParseFile(const AFileName: string): IYAMLDocument;
var
  lOptions: IYAMLParserOptions;
begin
  lOptions := ParserOptions;
  if SameText(TPath.GetExtension(AFileName), scJsonExtension) then
  begin
    lOptions.InputFormat := TYAMLInputFormat.yifJSON;
  end;
  try
    Result := TYAML.LoadFromString(ReadConfigText(AFileName), lOptions);
  except
    on E: EYAMLParseException do
    begin
      raise EConfigError.Create(AFileName, E.Message);
    end;
  end;
end;

class procedure TConfig.Load(const ANode: IYAMLValue; const ATarget: TObject; const APath: string);
begin
  LoadObject(ANode, ATarget, APath);
end;

class procedure TConfig.LoadFromString(const AText: string; const ATarget: TObject);
begin
  LoadObject(ParseText(AText).Root, ATarget, '');
end;

class procedure TConfig.LoadFromFile(const AFileName: string; const ATarget: TObject);
begin
  LoadObject(LoadDocument(AFileName).Root, ATarget, '');
end;

class function TConfig.LoadDocument(const AFileName: string): IYAMLDocument;
var
  lRoot: IYAMLValue;
  lValue: IYAMLValue;
  lSecretsFile: string;
  lRequired: Boolean;
  lSource: TSecretSource;
begin
  Result := ParseFile(AFileName);
  lRoot := Result.Root;
  if (lRoot = nil) or not (lRoot.IsMapping or lRoot.IsSequence) then
  begin
    Exit;
  end;
  lSecretsFile := TPath.Combine(TPath.GetDirectoryName(TPath.GetFullPath(AFileName)), scSecretsFileName);
  lRequired := False;
  if lRoot.IsMapping and lRoot.AsMapping.ContainsKey(scSecretsKey) then
  begin
    lValue := lRoot.AsMapping.Items[scSecretsKey];
    if not (lValue.IsScalar and lValue.IsString) or (Trim(lValue.AsString) = '') then
    begin
      raise EConfigError.Create(scSecretsKey, _(rsSecretsKey));
    end;
    lSecretsFile := TPath.Combine(TPath.GetDirectoryName(TPath.GetFullPath(AFileName)),
      Trim(lValue.AsString));
    lRequired := True;
    lRoot.AsMapping.Remove(scSecretsKey);
  end;
  lSource := TSecretSource.Create(lSecretsFile, lRequired);
  try
    ResolveNode(lRoot, '', lSource);
  finally
    lSource.Free;
  end;
end;

class procedure TConfig.ReadSecretsFile(const AFileName: string; const ASecrets: TDictionary<string, string>);
var
  lLines: TArray<string>;
  lLine: string;
  lName: string;
  lSeparator: Integer;
  i: Integer;
begin
  lLines := ReadConfigText(AFileName).Replace(#13#10, #10).Replace(#13, #10).Split([#10]);
  for i := 0 to High(lLines) do
  begin
    lLine := Trim(lLines[i]);
    if (lLine = '') or lLine.StartsWith(scSecretComment) then
    begin
      Continue;
    end;
    lSeparator := Pos(scSecretSeparator, lLine);
    lName := Trim(Copy(lLine, 1, lSeparator - 1));
    if (lSeparator = 0) or (lName = '') then
    begin
      raise EConfigError.Create(AFileName, Format(_(rsSecretsLine), [i + 1]));
    end;
    if ASecrets.ContainsKey(lName) then
    begin
      raise EConfigError.Create(AFileName, Format(_(rsSecretsDouble), [i + 1, lName]));
    end;
    ASecrets.Add(lName, Trim(Copy(lLine, lSeparator + 1, MaxInt)));
  end;
end;

class function TConfig.ToDocument(const ASource: TObject): IYAMLDocument;
begin
  Result := TYAML.CreateMapping;
  WriteObject(Result.Root.AsMapping, ASource);
end;

class function TConfig.SaveToString(const ASource: TObject): string;
begin
  Result := TYAML.WriteToString(ToDocument(ASource));
end;

class procedure TConfig.SaveToFile(const AFileName: string; const ASource: TObject);
begin
  TAtomicFile.WriteText(AFileName, SaveToString(ASource));
end;

class function TConfig.ToJson(const ANode: IYAMLValue): TJSONValue;
begin
  Result := TJSONObject.ParseJSONValue(TYAML.WriteToJSONString(ANode), False, True);
  if Result = nil then
  begin
    raise EConfigError.Create(scRootPath, _(rsNotJson));
  end;
end;

class procedure TConfig.ConvertJsonFile(const AJsonFile, AYamlFile: string);
begin
  TAtomicFile.WriteText(AYamlFile, TYAML.WriteToString(ParseFile(AJsonFile)));
end;

initialization
  GConverterLock := TCriticalSection.Create;
  GConverters := TDictionary<PTypeInfo, TConfigConverter>.Create;

finalization
  FreeAndNil(GConverters);
  FreeAndNil(GConverterLock);

end.
