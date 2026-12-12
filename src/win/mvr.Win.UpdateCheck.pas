unit mvr.Win.UpdateCheck;

{ Fetches the latest release of a GitHub repository over WinHTTP (mvr.Win.Http), following the convention of
  mvr.Core.UpdateCheck: version.json asset first (counted by GitHub), the API as fallback. Windows only.

  Blocking: call it from a background thread (TThread.CreateAnonymousThread) and marshal the result back with
  TThread.Queue, guarded by an ICallbackGuard (mvr.Core.CallbackGuard).

  Origin: DesktopIconKeeper (TUpdateCheck.FetchLatestRelease) and RDCManagerX (RdcFetchLatestRelease). }

interface

uses
  mvr.Core.UpdateCheck;

type
  /// <summary>WinHTTP update check.</summary>
  TWinUpdateCheck = class
  public
    /// <summary>The latest release of ARepo. AUserAgent: the app name (GitHub requires a User-Agent).</summary>
    class function FetchLatestRelease(const ARepo: TGitHubRepo; const AUserAgent: string;
      out ARelease: TReleaseInfo; out AError: string): Boolean; static;
  end;

implementation

uses
  System.SysUtils,
  mvr.Core.Lang,
  mvr.Win.Http;

resourcestring
  rsNoVersionInAnswer = 'geen versie in het antwoord';

class function TWinUpdateCheck.FetchLatestRelease(const ARepo: TGitHubRepo; const AUserAgent: string;
  out ARelease: TReleaseInfo; out AError: string): Boolean;
var
  lClient: THttpsClient;
  lResult: THttpResult;
begin
  ARelease := Default(TReleaseInfo);
  AError := '';
  lClient := nil;
  try
    lClient := THttpsClient.Create(AUserAgent);
    // First version.json of the latest release: GitHub counts its downloads, the only way to see how many update
    // checks there are. A release without it (or an error) falls back to the API.
    lResult := lClient.Get(TUpdateCheck.scGitHubHost, ARepo.VersionAssetPath, TUpdateCheck.IsAllowedDownloadUrl);
    if lResult.IsOk and TUpdateCheck.ParseRelease(lResult.Body, ARepo, ARelease) then
      exit(True);
    lResult := lClient.Get(TUpdateCheck.scApiHost, ARepo.ApiLatestPath);
    if not lResult.IsOk then
    begin
      AError := lResult.Error;
      exit(False);
    end;
    Result := TUpdateCheck.ParseRelease(lResult.Body, ARepo, ARelease);
    if not Result then
    begin
      AError := _(rsNoVersionInAnswer);
    end;
  finally
    FreeAndNil(lClient);
  end;
end;

end.
