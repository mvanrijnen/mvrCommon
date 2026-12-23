unit mvr.Core.Lang;

(* User interface language: Dutch (source language) or English, through gettext catalogues (.po).

  Origin: RDCManagerX (RdcmX.Lang) and DesktopIconKeeper (IconKeeper.Core.Lang).

  - Source texts in code are Dutch resourcestrings. _(rsText) returns the text in the active language; use it on
    every use of a resourcestring, format strings included: Format(_(rsText), [...]).
  - English comes from .po catalogues embedded in the exe as RCDATA:
      LANG_EN       the project's own catalogue (the project's lang\en.po)
      MVR_LANG_EN   the mvrCommon catalogue (3thParty\mvrCommon\lang\en.po)
    The project includes both in its .rc. A project translation wins over an mvrCommon one for the same text.
    Keep them in step with tools\i18n.py (update/check), in the project and in mvrCommon.
  - The language is chosen at startup and may change while running (SetUiLanguage). Only the main thread switches;
    _ may be called from any thread, also during a switch: the English catalogue is built once and stays in memory.
  - Without a catalogue (Dutch) _ returns the source text unchanged.
  - Designer forms (.dfm/.fmx): TranslateComponent translates the stored texts of a form and everything it owns
    (Caption, Hint, TextHint, Title, Filter, Items, and Text of collection items such as status bar panels and list
    view columns). Call it once while the form is created (VCL: in an overridden DoCreate, before OnCreate). Only
    stored values are translated, so a control linked to an action keeps following its action. A DFM text whose
    accelerator (&) differs from the catalogue entry is still found. RTTI only, no VCL dependency.
  - Cross-platform: Windows reads the display language with GetUserDefaultUILanguage, POSIX reads LANG. *)

interface

uses
  System.Classes,
  System.Generics.Collections;

type
  {$SCOPEDENUMS ON}
  /// <summary>Language setting: System follows the Windows display language.</summary>
  TUiLanguage = (System, Dutch, English);
  {$SCOPEDENUMS OFF}

const
  /// <summary>The names as stored in settings files.</summary>
  cUiLanguageNames: array[TUiLanguage] of string = ('system', 'nl', 'en');
  /// <summary>RCDATA resource with the project's English catalogue.</summary>
  scAppCatalogueResource = 'LANG_EN';
  /// <summary>RCDATA resource with the mvrCommon English catalogue.</summary>
  scCommonCatalogueResource = 'MVR_LANG_EN';

/// <summary>Language from its settings name; unknown = System.</summary>
function UiLanguageFromName(const AName: string): TUiLanguage;
/// <summary>'nl' when the Windows display language is Dutch, else 'en'.</summary>
function SystemLanguageCode: string;
/// <summary>'en' or 'nl' for a language setting (System follows Windows).</summary>
function ResolveLanguageCode(const ALanguage: TUiLanguage): string;
/// <summary>Activates a language ('en' or 'nl'). 'en' loads the embedded catalogues; without any it stays Dutch.</summary>
procedure SetUiLanguage(const ACode: string);
/// <summary>The active language: 'en' or 'nl'.</summary>
function UiLanguageCode: string;
/// <summary>The text in the active language; the Dutch source text when there is no translation.</summary>
function _(const AText: string): string;
/// <summary>Reads a .po catalogue (msgid/msgstr with continuation lines) into ACatalogue. Empty msgstr and the header are skipped.</summary>
procedure ParsePoCatalogue(const AText: string; const ACatalogue: TDictionary<string, string>);
/// <summary>Translates the stored designer texts of AComponent and everything it owns with the active catalogue.
/// Does nothing while the language is Dutch.</summary>
procedure TranslateComponent(const AComponent: TComponent);
/// <summary>Same as TranslateComponent with an explicit catalogue (nil = nothing to do); for tests and tools.</summary>
procedure TranslateComponentWith(const AComponent: TComponent; const ACatalogue: TDictionary<string, string>);

implementation

uses
  {$IFDEF MSWINDOWS}
  Winapi.Windows,
  {$ENDIF}
  System.SysUtils,
  System.TypInfo,
  System.Types;

const
  scDutch = 'nl';
  scEnglish = 'en';
  scMsgId = 'msgid ';
  scMsgStr = 'msgstr ';
  cByteOrderMark = #$FEFF;
  scTextProperties: array[0..4] of string = ('Caption', 'Hint', 'TextHint', 'Title', 'Filter');
  scCollectionTextProperty = 'Text';
  scItemsProperty = 'Items';
  scItemIndexProperty = 'ItemIndex';

var
  // The active catalogue: nil (Dutch) or GEnglish. GEnglish is complete before it becomes active and is only freed at
  // the end, because another thread may be reading it.
  GCatalogue: TDictionary<string, string>;
  GEnglish: TDictionary<string, string>;
  GLanguageCode: string = scDutch;

function UiLanguageFromName(const AName: string): TUiLanguage;
begin
  for Result := Low(TUiLanguage) to High(TUiLanguage) do
  begin
    if SameText(cUiLanguageNames[Result], AName) then
      exit;
  end;
  Result := TUiLanguage.System;
end;

function SystemLanguageCode: string;
{$IFDEF MSWINDOWS}
const
  cPrimaryLanguageMask = $3FF;
{$ENDIF}
var
  lIsDutch: Boolean;
begin
  {$IFDEF MSWINDOWS}
  lIsDutch := (GetUserDefaultUILanguage and cPrimaryLanguageMask) = LANG_DUTCH;
  {$ELSE}
  lIsDutch := GetEnvironmentVariable('LANG').StartsWith(scDutch, True);
  {$ENDIF}
  if lIsDutch then
  begin
    Result := scDutch;
  end
  else
  begin
    Result := scEnglish;
  end;
end;

function ResolveLanguageCode(const ALanguage: TUiLanguage): string;
begin
  case ALanguage of
    TUiLanguage.English:
      begin
        Result := scEnglish;
      end;
    TUiLanguage.Dutch:
      begin
        Result := scDutch;
      end;
  else
    Result := SystemLanguageCode;
  end;
end;

function UnescapePo(const AText: string): string;
var
  lBuilder: TStringBuilder;
  lIndex: Integer;
begin
  lBuilder := nil;
  try
    lBuilder := TStringBuilder.Create(Length(AText));
    lIndex := 1;
    while lIndex <= Length(AText) do
    begin
      if (AText[lIndex] = '\') and (lIndex < Length(AText)) then
      begin
        Inc(lIndex);
        case AText[lIndex] of
          'n':
            begin
              lBuilder.Append(#10);
            end;
          'r':
            begin
              lBuilder.Append(#13);
            end;
          't':
            begin
              lBuilder.Append(#9);
            end;
        else
          // \" and \\
          lBuilder.Append(AText[lIndex]);
        end;
      end
      else
      begin
        lBuilder.Append(AText[lIndex]);
      end;
      Inc(lIndex);
    end;
    Result := lBuilder.ToString;
  finally
    FreeAndNil(lBuilder);
  end;
end;

{ The unescaped content of a quoted PO string ("..."); '' when the line is not one. }
function GetQuotedPoValue(const ALine: string): string;
var
  lLine: string;
begin
  lLine := Trim(ALine);
  if (Length(lLine) >= 2) and (lLine[1] = '"') and (lLine[Length(lLine)] = '"') then
  begin
    Result := UnescapePo(Copy(lLine, 2, Length(lLine) - 2));
  end
  else
  begin
    Result := '';
  end;
end;

procedure ParsePoCatalogue(const AText: string; const ACatalogue: TDictionary<string, string>);
type
  {$SCOPEDENUMS ON}
  TPart = (None, Id, Str);
  {$SCOPEDENUMS OFF}
var
  lId: string;
  lLine: string;
  lLines: TStringList;
  lPart: TPart;
  lStr: string;

  procedure Flush;
  begin
    // AddOrSetValue, not TryAdd: within one catalogue the last entry wins; across catalogues the caller sets the order.
    if (lPart <> TPart.None) and (lId <> '') and (lStr <> '') then
    begin
      ACatalogue.AddOrSetValue(lId, lStr);
    end;
    lId := '';
    lStr := '';
    lPart := TPart.None;
  end;

begin
  lLines := nil;
  try
    lLines := TStringList.Create;
    lLines.Text := AText;
    lPart := TPart.None;
    for lLine in lLines do
    begin
      if lLine.StartsWith(scMsgId) then
      begin
        Flush;
        lPart := TPart.Id;
        lId := GetQuotedPoValue(Copy(lLine, Length(scMsgId) + 1, MaxInt));
      end
      else if lLine.StartsWith(scMsgStr) then
      begin
        lPart := TPart.Str;
        lStr := GetQuotedPoValue(Copy(lLine, Length(scMsgStr) + 1, MaxInt));
      end
      else if Trim(lLine).StartsWith('"') then
      begin
        case lPart of
          TPart.Id:
            begin
              lId := lId + GetQuotedPoValue(lLine);
            end;
          TPart.Str:
            begin
              lStr := lStr + GetQuotedPoValue(lLine);
            end;
        end;
      end
      else if Trim(lLine) = '' then
      begin
        Flush;
      end;
      // Comments (#) are skipped.
    end;
    Flush;
  finally
    FreeAndNil(lLines);
  end;
end;

function LoadCatalogueResource(const AResource: string): string;
var
  lBytes: TBytes;
  lStream: TResourceStream;
begin
  Result := '';
  if FindResource(HInstance, PChar(AResource), PChar(RT_RCDATA)) = 0 then
    exit;
  lStream := nil;
  try
    lStream := TResourceStream.Create(HInstance, AResource, RT_RCDATA);
    SetLength(lBytes, lStream.Size);
    if Length(lBytes) > 0 then
    begin
      lStream.ReadBuffer(lBytes[0], Length(lBytes));
    end;
  finally
    FreeAndNil(lStream);
  end;
  Result := TEncoding.UTF8.GetString(lBytes);
  if Result.StartsWith(cByteOrderMark) then
  begin
    Delete(Result, 1, 1);
  end;
end;

procedure SetUiLanguage(const ACode: string);
var
  lCommon: string;
  lApp: string;
  lCatalogue: TDictionary<string, string>;
begin
  if not SameText(ACode, scEnglish) then
  begin
    GCatalogue := nil;
    GLanguageCode := scDutch;
    exit;
  end;
  if GEnglish <> nil then
  begin
    GCatalogue := GEnglish;
    GLanguageCode := scEnglish;
    exit;
  end;
  lCommon := LoadCatalogueResource(scCommonCatalogueResource);
  lApp := LoadCatalogueResource(scAppCatalogueResource);
  if (lCommon = '') and (lApp = '') then
    exit;
  lCatalogue := TDictionary<string, string>.Create;
  try
    // mvrCommon first, then the project: for the same source text the project's translation wins.
    ParsePoCatalogue(lCommon, lCatalogue);
    ParsePoCatalogue(lApp, lCatalogue);
  except
    lCatalogue.Free;
    raise;
  end;
  GEnglish := lCatalogue;
  GCatalogue := GEnglish;
  GLanguageCode := scEnglish;
end;

function UiLanguageCode: string;
begin
  Result := GLanguageCode;
end;

function _(const AText: string): string;
var
  lCatalogue: TDictionary<string, string>;
begin
  // Read once: the main thread may switch in between.
  lCatalogue := GCatalogue;
  if (lCatalogue = nil) or not lCatalogue.TryGetValue(AText, Result) then
  begin
    Result := AText;
  end;
end;

{ Removes the accelerator markers of a caption ('&Save' -> 'Save', '&&' -> '&'), like Vcl.Menus.StripHotkey
  (not used here so the unit stays free of the VCL). }
function StripAccelerators(const AText: string): string;
var
  lBuilder: TStringBuilder;
  lIndex: Integer;
begin
  lBuilder := nil;
  try
    lBuilder := TStringBuilder.Create(Length(AText));
    lIndex := 1;
    while lIndex <= Length(AText) do
    begin
      if AText[lIndex] = '&' then
      begin
        if (lIndex < Length(AText)) and (AText[lIndex + 1] = '&') then
        begin
          lBuilder.Append('&');
          Inc(lIndex);
        end;
      end
      else
      begin
        lBuilder.Append(AText[lIndex]);
      end;
      Inc(lIndex);
    end;
    Result := lBuilder.ToString;
  finally
    FreeAndNil(lBuilder);
  end;
end;

{ Like _, but also finds a designer text whose accelerator (&) differs from the catalogue entry. }
function TranslateDesignerText(const AText: string; const ACatalogue: TDictionary<string, string>): string;
var
  lStripped: string;
begin
  Result := AText;
  if AText = '' then
    exit;
  if ACatalogue.TryGetValue(AText, Result) then
    exit;
  lStripped := StripAccelerators(AText);
  if (lStripped = AText) or not ACatalogue.TryGetValue(lStripped, Result) then
  begin
    Result := AText;
  end;
end;

function IsTextProperty(const AName: string; const AIsCollectionItem: Boolean): Boolean;
var
  lName: string;
begin
  for lName in scTextProperties do
  begin
    if SameText(lName, AName) then
      exit(True);
  end;
  Result := AIsCollectionItem and SameText(AName, scCollectionTextProperty);
end;

procedure TranslateStrings(const AOwner: TObject; const AStrings: TStrings; const ACatalogue: TDictionary<string, string>);
var
  lIndex: Integer;
  lItemIndex: Integer;
  lText: string;
begin
  // Replacing an item can reset the selection of a combo box or radio group: keep ItemIndex.
  lItemIndex := -1;
  if IsPublishedProp(AOwner, scItemIndexProperty) then
  begin
    lItemIndex := GetOrdProp(AOwner, scItemIndexProperty);
  end;
  AStrings.BeginUpdate;
  try
    for lIndex := 0 to AStrings.Count - 1 do
    begin
      lText := TranslateDesignerText(AStrings[lIndex], ACatalogue);
      if lText <> AStrings[lIndex] then
      begin
        AStrings[lIndex] := lText;
      end;
    end;
  finally
    AStrings.EndUpdate;
  end;
  if (lItemIndex >= 0) and (lItemIndex < AStrings.Count) then
  begin
    SetOrdProp(AOwner, scItemIndexProperty, lItemIndex);
  end;
end;

procedure TranslateObject(const AObject: TObject; const AIsCollectionItem: Boolean;
  const ACatalogue: TDictionary<string, string>); forward;

procedure TranslateCollection(const ACollection: TCollection; const ACatalogue: TDictionary<string, string>);
var
  lIndex: Integer;
begin
  for lIndex := 0 to ACollection.Count - 1 do
  begin
    TranslateObject(ACollection.Items[lIndex], True, ACatalogue);
  end;
end;

procedure TranslateObject(const AObject: TObject; const AIsCollectionItem: Boolean;
  const ACatalogue: TDictionary<string, string>);
var
  lCount: Integer;
  lIndex: Integer;
  lList: PPropList;
  lName: string;
  lProp: PPropInfo;
  lText: string;
  lValue: TObject;
begin
  if (AObject = nil) or (AObject.ClassInfo = nil) then
    exit;
  lCount := GetPropList(PTypeInfo(AObject.ClassInfo), lList);
  try
    for lIndex := 0 to lCount - 1 do
    begin
      lProp := lList[lIndex];
      lName := string(lProp.Name);
      case lProp.PropType^.Kind of
        tkUString, tkLString, tkWString, tkString:
          begin
            if (lProp.SetProc <> nil) and IsTextProperty(lName, AIsCollectionItem) and IsStoredProp(AObject, lProp) then
            begin
              lText := GetStrProp(AObject, lProp);
              if lText <> '' then
              begin
                SetStrProp(AObject, lProp, TranslateDesignerText(lText, ACatalogue));
              end;
            end;
          end;
        tkClass:
          begin
            lValue := GetObjectProp(AObject, lProp);
            if lValue is TStrings then
            begin
              if SameText(lName, scItemsProperty) then
              begin
                TranslateStrings(AObject, TStrings(lValue), ACatalogue);
              end;
            end
            else if lValue is TCollection then
            begin
              TranslateCollection(TCollection(lValue), ACatalogue);
            end
            else if (lValue is TComponent) and (csSubComponent in TComponent(lValue).ComponentStyle) then
            begin
              TranslateObject(lValue, False, ACatalogue);
            end;
          end;
      end;
    end;
  finally
    FreeMem(lList);
  end;
end;

procedure TranslateComponentWith(const AComponent: TComponent; const ACatalogue: TDictionary<string, string>);
var
  lIndex: Integer;
begin
  if (AComponent = nil) or (ACatalogue = nil) then
    exit;
  TranslateObject(AComponent, False, ACatalogue);
  for lIndex := 0 to AComponent.ComponentCount - 1 do
  begin
    TranslateComponentWith(AComponent.Components[lIndex], ACatalogue);
  end;
end;

procedure TranslateComponent(const AComponent: TComponent);
begin
  TranslateComponentWith(AComponent, GCatalogue);
end;

initialization

finalization
  GCatalogue := nil;
  FreeAndNil(GEnglish);

end.
