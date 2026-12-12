unit mvr.Core.Version;

{ Version numbers: validation, comparison and the version of the running exe. Cross-platform, except
  GetFileVersion (Windows version resource).

  Origin: RDCManagerX (RdcCompareVersions/RdcIsVersion, TfrmMain.AppVersionNumber), DesktopIconKeeper
  (TUpdateCheck.CompareVersions/GetAppVersion) and IPTVGateway (CompareAppVersions/IsValidAppVersion).

  Both schemes in use are supported: the date scheme yyyy.mm.dd.xxx (DesktopIconKeeper, RDCManagerX) and plain
  major.minor[.patch[.build]] (IPTVGateway, CoinTrader). A version is 1 to 4 numeric parts separated by dots;
  missing parts count as 0 when comparing (1.2 = 1.2.0). }

interface

type
  /// <summary>Version helpers.</summary>
  TAppVersion = class
  public
    const
      cMaxParts = 4;
      cMaxPartLength = 6;
      /// <summary>Format of the date scheme: 2026.12.12.002.</summary>
      scDateFormat = '%d.%.2d.%.2d.%.3d';
      /// <summary>Format of a plain four-part version: 1.2.44.0.</summary>
      scPlainFormat = '%d.%d.%d.%d';
    /// <summary>1 to 4 parts of only digits (no sign, no hex), each at most cMaxPartLength long.</summary>
    class function IsVersion(const AVersion: string): Boolean; static;
    /// <summary>Compares part by part: &lt; 0, 0 or &gt; 0. Missing parts count as 0; invalid input counts as 0.0.0.0.</summary>
    class function Compare(const ALeft, ARight: string): Integer; static;
    /// <summary>Is ACandidate a valid version newer than ACurrent? An empty or invalid ACurrent counts as older.</summary>
    class function IsNewer(const ACandidate, ACurrent: string): Boolean; static;
    /// <summary>Strips a leading 'v' or 'V' of a tag (v2026.12.12.002 -&gt; 2026.12.12.002).</summary>
    class function FromTag(const ATag: string): string; static;
    {$IFDEF MSWINDOWS}
    /// <summary>FILEVERSION of AFileName (default: the running exe) in AFormat (scDateFormat or scPlainFormat);
    /// '' when the file has no version resource.</summary>
    class function GetFileVersion(const AFileName: string = ''; const AFormat: string = scDateFormat): string; static;
    {$ENDIF}
  end;

implementation

uses
  {$IFDEF MSWINDOWS}
  Winapi.Windows,
  {$ENDIF}
  System.SysUtils;

const
  scSeparator = '.';
  scTagPrefix = 'v';

function TryGetParts(const AVersion: string; out AParts: TArray<Integer>): Boolean;
var
  lTexts: TArray<string>;
  lChar: Char;
  i: Integer;
begin
  SetLength(AParts, TAppVersion.cMaxParts);
  for i := 0 to High(AParts) do
  begin
    AParts[i] := 0;
  end;
  lTexts := AVersion.Split([scSeparator]);
  Result := (Length(lTexts) >= 1) and (Length(lTexts) <= TAppVersion.cMaxParts);
  if not Result then
    exit;
  for i := 0 to High(lTexts) do
  begin
    // TryStrToInt alone also accepts '0x7', '$7' and a sign.
    Result := (lTexts[i] <> '') and (Length(lTexts[i]) <= TAppVersion.cMaxPartLength);
    for lChar in lTexts[i] do
    begin
      if not CharInSet(lChar, ['0'..'9']) then
      begin
        Result := False;
      end;
    end;
    if not Result or not TryStrToInt(lTexts[i], AParts[i]) then
    begin
      Result := False;
      exit;
    end;
  end;
end;

class function TAppVersion.IsVersion(const AVersion: string): Boolean;
var
  lParts: TArray<Integer>;
begin
  Result := TryGetParts(AVersion, lParts);
end;

class function TAppVersion.Compare(const ALeft, ARight: string): Integer;
var
  lLeft: TArray<Integer>;
  lRight: TArray<Integer>;
  i: Integer;
begin
  if not TryGetParts(ALeft, lLeft) then
  begin
    TryGetParts('0', lLeft);
  end;
  if not TryGetParts(ARight, lRight) then
  begin
    TryGetParts('0', lRight);
  end;
  for i := 0 to cMaxParts - 1 do
  begin
    if lLeft[i] <> lRight[i] then
      exit(lLeft[i] - lRight[i]);
  end;
  Result := 0;
end;

class function TAppVersion.IsNewer(const ACandidate, ACurrent: string): Boolean;
begin
  Result := IsVersion(ACandidate) and (not IsVersion(ACurrent) or (Compare(ACandidate, ACurrent) > 0));
end;

class function TAppVersion.FromTag(const ATag: string): string;
begin
  Result := Trim(ATag);
  if Result.StartsWith(scTagPrefix, True) then
  begin
    Delete(Result, 1, Length(scTagPrefix));
  end;
end;

{$IFDEF MSWINDOWS}
class function TAppVersion.GetFileVersion(const AFileName, AFormat: string): string;
var
  lFileName: string;
  lHandle: DWORD;
  lSize: DWORD;
  lBuffer: TBytes;
  lInfo: PVSFixedFileInfo;
  lInfoSize: UINT;
begin
  Result := '';
  lFileName := AFileName;
  if lFileName = '' then
  begin
    lFileName := ParamStr(0);
  end;
  lSize := GetFileVersionInfoSize(PChar(lFileName), lHandle);
  if lSize = 0 then
    exit;
  SetLength(lBuffer, lSize);
  if not GetFileVersionInfo(PChar(lFileName), 0, lSize, @lBuffer[0]) then
    exit;
  if not VerQueryValue(@lBuffer[0], '\', Pointer(lInfo), lInfoSize) or (lInfoSize < SizeOf(TVSFixedFileInfo)) then
    exit;
  Result := Format(AFormat, [HiWord(lInfo.dwFileVersionMS), LoWord(lInfo.dwFileVersionMS),
    HiWord(lInfo.dwFileVersionLS), LoWord(lInfo.dwFileVersionLS)]);
end;
{$ENDIF}

end.
