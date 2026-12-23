unit mvr.Core.UpdateCheck;

(* Update check against GitHub releases: the platform-neutral part (URLs, parsing, validation, "is it due").
  The download itself is mvr.Win.UpdateCheck (WinHTTP); a service may fetch with its own HTTP client and use only
  this unit. Cross-platform (RTL only).

  Origin: RDCManagerX (RdcmX.UpdateCheck), DesktopIconKeeper (IconKeeper.Core.UpdateCheck) and IPTVGateway
  (IPTV.App.UpdateCheck).

  The convention every project follows:
  - Every release carries a small asset version.json. The app downloads
    https://github.com/<owner>/<repo>/releases/latest/download/version.json first: GitHub counts asset downloads,
    so its download count is the number of update checks (recorded daily by templates\github\workflows\stats.yml).
  - Fallback: the API https://api.github.com/repos/<owner>/<repo>/releases/latest (not counted).
  - Accepted answers: the API shape {"tag_name":"v1.2.3","html_url":"..."} (written by tools\Release.psm1) or the
    short manifest {"version":"1.2.3"} (IPTVGateway).
  - Only a release page of the same repository is ever opened; anything else becomes .../releases/latest.
  - Nothing is downloaded or run: the result is a version number and a page for the browser. *)

interface

type
  /// <summary>A GitHub repository.</summary>
  TGitHubRepo = record
    /// <summary>Owner (user or organisation), e.g. mvanrijnen.</summary>
    Owner: string;
    /// <summary>Repository name, e.g. DesktopIconKeeper.</summary>
    Name: string;
    /// <summary>Creates the record.</summary>
    class function Create(const AOwner, AName: string): TGitHubRepo; static;
    /// <summary>https://github.com/&lt;owner&gt;/&lt;repo&gt;/releases</summary>
    function ReleasesUrl: string;
    /// <summary>Path (on github.com) of the version.json asset of the latest release.</summary>
    function VersionAssetPath: string;
    /// <summary>Path (on api.github.com) of the latest release.</summary>
    function ApiLatestPath: string;
    /// <summary>Release page of a version: https://github.com/&lt;owner&gt;/&lt;repo&gt;/releases/tag/v&lt;version&gt;.
    /// Only for a version that passed TAppVersion.IsVersion (it becomes part of the URL).</summary>
    function ReleaseTagUrl(const AVersion: string): string;
  end;

  /// <summary>The latest release according to GitHub.</summary>
  TReleaseInfo = record
    /// <summary>Version without the "v" of the tag.</summary>
    Version: string;
    /// <summary>Release page on GitHub (always below the repository's ReleasesUrl).</summary>
    PageUrl: string;
  end;

  /// <summary>Platform-neutral update check helpers.</summary>
  TUpdateCheck = class
  public
    const
      scGitHubHost = 'github.com';
      scApiHost = 'api.github.com';
      scVersionAsset = 'version.json';
      /// <summary>Default interval between automatic checks.</summary>
      cDefaultIntervalHours = 24;
    /// <summary>Reads an answer (API shape or short manifest). False when there is no valid version in it. Only JSON
    /// string values count; any other JSON (a number, an array, another shape) gives False, never an exception.</summary>
    class function ParseRelease(const AJson: string; const ARepo: TGitHubRepo; out ARelease: TReleaseInfo): Boolean; static;
    /// <summary>May a release asset download end at AUrl after redirects (https; github.com or *.githubusercontent.com)?</summary>
    class function IsAllowedDownloadUrl(const AUrl: string): Boolean; static;
    /// <summary>Is an automatic check due? ALastUtc = 0 means never checked.</summary>
    class function IsDue(const ALastUtc, ANowUtc: TDateTime; const AIntervalHours: Integer = cDefaultIntervalHours): Boolean; static;
    /// <summary>The version.json text for a release (what tools\Release.psm1 writes).</summary>
    class function BuildVersionJson(const ARepo: TGitHubRepo; const AVersion: string): string; static;
  end;

implementation

uses
  System.DateUtils,
  System.JSON,
  System.SysUtils,
  mvr.Core.Url,
  mvr.Core.Version;

const
  scHttps = 'https://';
  scAssetHostSuffix = '.githubusercontent.com';
  scTagPrefix = 'v';
  scTagPath = '/tag/';
  scLatestPath = '/latest';
  scJsonTagName = 'tag_name';
  scJsonHtmlUrl = 'html_url';
  scJsonVersion = 'version';
  scReleasesFormat = 'https://github.com/%s/%s/releases';
  scAssetPathFormat = '/%s/%s/releases/latest/download/version.json';
  scApiPathFormat = '/repos/%s/%s/releases/latest';

class function TGitHubRepo.Create(const AOwner, AName: string): TGitHubRepo;
begin
  Result.Owner := AOwner;
  Result.Name := AName;
end;

function TGitHubRepo.ReleasesUrl: string;
begin
  Result := Format(scReleasesFormat, [Owner, Name]);
end;

function TGitHubRepo.VersionAssetPath: string;
begin
  Result := Format(scAssetPathFormat, [Owner, Name]);
end;

function TGitHubRepo.ApiLatestPath: string;
begin
  Result := Format(scApiPathFormat, [Owner, Name]);
end;

function TGitHubRepo.ReleaseTagUrl(const AVersion: string): string;
begin
  Result := ReleasesUrl + scTagPath + scTagPrefix + AVersion;
end;

// The value of AName when it is a JSON string, else ''.
function StringField(const AObject: TJSONObject; const AName: string): string;
var
  lValue: TJSONValue;
begin
  Result := '';
  lValue := AObject.GetValue(AName);
  if lValue is TJSONString then
  begin
    Result := TJSONString(lValue).Value;
  end;
end;

class function TUpdateCheck.ParseRelease(const AJson: string; const ARepo: TGitHubRepo; out ARelease: TReleaseInfo): Boolean;
var
  lRoot: TJSONValue;
  lTag: string;
  lUrl: string;
  lVersion: string;
begin
  ARelease := Default(TReleaseInfo);
  Result := False;
  lRoot := nil;
  try
    lRoot := TJSONObject.ParseJSONValue(AJson);
    if not (lRoot is TJSONObject) then
      exit;
    lTag := StringField(TJSONObject(lRoot), scJsonTagName);
    lUrl := StringField(TJSONObject(lRoot), scJsonHtmlUrl);
    if lTag = '' then
    begin
      lTag := StringField(TJSONObject(lRoot), scJsonVersion);
    end;
  finally
    FreeAndNil(lRoot);
  end;
  lVersion := TAppVersion.FromTag(lTag);
  if not TAppVersion.IsVersion(lVersion) then
    exit;
  ARelease.Version := lVersion;
  // Only ever a release page of this repository (no other site, no characters that change the URL).
  if lUrl = ARepo.ReleaseTagUrl(lVersion) then
  begin
    ARelease.PageUrl := lUrl;
  end
  else
  begin
    ARelease.PageUrl := ARepo.ReleasesUrl + scLatestPath;
  end;
  Result := True;
end;

class function TUpdateCheck.IsAllowedDownloadUrl(const AUrl: string): Boolean;
var
  lHost: string;
begin
  if not AUrl.StartsWith(scHttps, True) then
    exit(False);
  lHost := TUrl.Host(AUrl);
  // No user info and no port: right after the scheme comes the host, and then the path.
  Result := ((lHost = scGitHubHost) or lHost.EndsWith(scAssetHostSuffix))
    and AUrl.Substring(Length(scHttps)).StartsWith(lHost + '/', True);
end;

class function TUpdateCheck.IsDue(const ALastUtc, ANowUtc: TDateTime; const AIntervalHours: Integer): Boolean;
begin
  // A last check in the future (clock set back) counts as due, so the check never stalls.
  Result := (ALastUtc <= 0) or (ALastUtc > ANowUtc) or (HoursBetween(ANowUtc, ALastUtc) >= AIntervalHours);
end;

class function TUpdateCheck.BuildVersionJson(const ARepo: TGitHubRepo; const AVersion: string): string;
var
  lRoot: TJSONObject;
begin
  lRoot := nil;
  try
    lRoot := TJSONObject.Create;
    lRoot.AddPair(scJsonTagName, scTagPrefix + AVersion);
    lRoot.AddPair(scJsonHtmlUrl, ARepo.ReleaseTagUrl(AVersion));
    Result := lRoot.ToJSON;
  finally
    FreeAndNil(lRoot);
  end;
end;

end.
