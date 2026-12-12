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
    _ may be called from any thread as long as no switch is in progress.
  - Without a catalogue (Dutch) _ returns the source text unchanged.
  - Cross-platform: Windows reads the display language with GetUserDefaultUILanguage, POSIX reads LANG. *)

interface

uses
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

implementation

uses
  {$IFDEF MSWINDOWS}
  Winapi.Windows,
  {$ENDIF}
  System.Classes,
  System.SysUtils,
  System.Types;

const
  scDutch = 'nl';
  scEnglish = 'en';
  scMsgId = 'msgid ';
  scMsgStr = 'msgstr ';
  cByteOrderMark = #$FEFF;

var
  GCatalogue: TDictionary<string, string>;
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
begin
  FreeAndNil(GCatalogue);
  GLanguageCode := scDutch;
  if not SameText(ACode, scEnglish) then
    exit;
  lCommon := LoadCatalogueResource(scCommonCatalogueResource);
  lApp := LoadCatalogueResource(scAppCatalogueResource);
  if (lCommon = '') and (lApp = '') then
    exit;
  GCatalogue := TDictionary<string, string>.Create;
  // mvrCommon first, then the project: for the same source text the project's translation wins.
  ParsePoCatalogue(lCommon, GCatalogue);
  ParsePoCatalogue(lApp, GCatalogue);
  GLanguageCode := scEnglish;
end;

function UiLanguageCode: string;
begin
  Result := GLanguageCode;
end;

function _(const AText: string): string;
begin
  if (GCatalogue = nil) or not GCatalogue.TryGetValue(AText, Result) then
  begin
    Result := AText;
  end;
end;

initialization

finalization
  FreeAndNil(GCatalogue);

end.
