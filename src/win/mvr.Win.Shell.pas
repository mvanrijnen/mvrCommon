unit mvr.Win.Shell;

{ Shell helpers: open URLs and files safely, known folders, the "started from Downloads" check. Windows only.

  Origin: RDCManagerX (RdcOpenAuthUrl in RdcmX.NetSafety, TfrmMain.WarnIfStartedFromDownloads, the ShellExecute
  calls for the manual, the log and the release page) and DesktopIconKeeper (opening the release page). }

interface

type
  /// <summary>Shell helpers.</summary>
  TShellHelper = class
  public
    /// <summary>Opens an https URL in the default browser. Refuses (False) anything that is not a safe https URL
    /// (TUrl.IsSafeHttpsUrl): ShellExecute on another string could start a program.</summary>
    class function OpenHttpsUrl(const AUrl: string): Boolean; static;
    /// <summary>Opens a local file with its associated program (a log file, a folder). False when it does not exist.</summary>
    class function OpenFile(const AFileName: string): Boolean; static;
    /// <summary>Opens Explorer with AFileName selected.</summary>
    class procedure ShowInExplorer(const AFileName: string); static;
    /// <summary>The Downloads folder of the current user, with a trailing delimiter ('' when unknown).</summary>
    class function DownloadsFolder: string; static;
    /// <summary>True when the running exe lives in (a subfolder of) Downloads. Warn the user: other downloaded
    /// files there (a planted DLL) can be loaded with the exe; see mvr.Win.DllSearch.</summary>
    class function IsRunningFromDownloads: Boolean; static;
  end;

implementation

uses
  Winapi.ActiveX,
  Winapi.KnownFolders,
  Winapi.ShellAPI,
  Winapi.ShlObj,
  Winapi.Windows,
  System.SysUtils,
  mvr.Core.Url;

const
  scOpenVerb = 'open';
  scExplorer = 'explorer.exe';
  scSelectFormat = '/select,"%s"';

class function TShellHelper.OpenHttpsUrl(const AUrl: string): Boolean;
begin
  Result := TUrl.IsSafeHttpsUrl(AUrl);
  if Result then
  begin
    Result := ShellExecute(0, scOpenVerb, PChar(AUrl), nil, nil, SW_SHOWNORMAL) > 32;
  end;
end;

class function TShellHelper.OpenFile(const AFileName: string): Boolean;
begin
  Result := FileExists(AFileName) or DirectoryExists(AFileName);
  if Result then
  begin
    Result := ShellExecute(0, scOpenVerb, PChar(AFileName), nil, nil, SW_SHOWNORMAL) > 32;
  end;
end;

class procedure TShellHelper.ShowInExplorer(const AFileName: string);
begin
  ShellExecute(0, scOpenVerb, scExplorer, PChar(Format(scSelectFormat, [AFileName])), nil, SW_SHOWNORMAL);
end;

class function TShellHelper.DownloadsFolder: string;
var
  lPath: PWideChar;
begin
  Result := '';
  lPath := nil;
  if Succeeded(SHGetKnownFolderPath(FOLDERID_Downloads, 0, 0, lPath)) then
  begin
    try
      Result := IncludeTrailingPathDelimiter(string(lPath));
    finally
      CoTaskMemFree(lPath);
    end;
  end;
end;

class function TShellHelper.IsRunningFromDownloads: Boolean;
var
  lDownloads: string;
begin
  lDownloads := DownloadsFolder;
  Result := (lDownloads <> '') and IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))).StartsWith(lDownloads, True);
end;

end.
