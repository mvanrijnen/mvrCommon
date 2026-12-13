unit mvr.Win.PinnedDll;

{ Loads a DLL that is embedded in the exe (RCDATA, plain or gzip) and pinned by SHA-256. Windows only.

  Origin: RDCManagerX (RdcmX.PinnedDll; used for WebView2Loader.dll and tsbridge.dll).

  - Installed versions (setup.exe/MSI) put <name>.dll next to the exe (Program Files: admin-only, and allowed by
    AppLocker/WDAC rules that block DLLs from the profile): used when its hash matches, nothing is extracted.
  - Otherwise (portable zip) it is extracted to <ExtractFolder>\<name>-<hash16>.dll (temp file + MoveFileEx; older
    extracted versions are cleaned up). Default ExtractFolder: %LOCALAPPDATA%\<AppName>\bin.
  - Compression = Gzip: the resource is a gzip file (e.g. a large Go DLL), decompressed while it is extracted. The
    pinned SHA-256 is always that of the DLL itself.
  - The file is opened without write/delete sharing, hashed, and loaded by full path while still held open, so it
    cannot be replaced between the check and the load.
  - LOAD_LIBRARY_SEARCH_SYSTEM32: its own imports come only from System32, never from the user-writable folder.
  - The DLL is never unloaded. }

interface

uses
  Winapi.Windows;

type
  {$SCOPEDENUMS ON}
  /// <summary>How the DLL is stored in the resource.</summary>
  TPinnedDllCompression = (None, Gzip);
  {$SCOPEDENUMS OFF}

  /// <summary>Where and how to load one pinned DLL.</summary>
  TPinnedDllSpec = record
    /// <summary>RCDATA resource name, e.g. WEBVIEW2LOADER.</summary>
    Resource: string;
    /// <summary>File name without extension, e.g. WebView2Loader.</summary>
    BaseName: string;
    /// <summary>Expected SHA-256, lower-case hex.</summary>
    Sha256: string;
    /// <summary>Folder an installer puts the DLL in; '' = the exe folder.</summary>
    InstallFolder: string;
    /// <summary>Folder to extract to; '' = %LOCALAPPDATA%\&lt;AppName&gt;\bin.</summary>
    ExtractFolder: string;
    /// <summary>App name for the default ExtractFolder.</summary>
    AppName: string;
    /// <summary>How the resource is stored (None by default).</summary>
    Compression: TPinnedDllCompression;
    /// <summary>Starts every spec with Compression = None, also one declared without Default().</summary>
    class operator Initialize(out ADest: TPinnedDllSpec);
  end;

  /// <summary>Loads hash-pinned DLLs.</summary>
  TPinnedDll = class
  public
    /// <summary>Loads the DLL. Returns the module (0 with AError) and the full path it was loaded from.</summary>
    class function Load(const ASpec: TPinnedDllSpec; out APath, AError: string): HMODULE; static;
    /// <summary>SHA-256 of a file as lower-case hex; '' when it cannot be read.</summary>
    class function FileSha256(const AFileName: string): string; static;
  end;

implementation

uses
  System.Classes,
  System.Hash,
  System.IOUtils,
  System.SysUtils,
  System.ZLib,
  mvr.Core.Files;

const
  cLoadLibrarySearchSystem32 = $00000800;
  cHashPrefixLength = 16;
  cGzipWindowBits = 15 + 16;
  cCopyBufferSize = 1024 * 1024;
  scDllExtension = '.dll';
  scBinFolder = 'bin';
  scExtractNameFormat = '%s-%s.dll';
  scWildcardSuffix = '-*.dll';
  scTempFormat = '%s.%s.tmp';
  scNoHash = '%s has no pinned hash in this build';
  scNotEmbedded = '%s is not embedded in this build';
  scChanged = '%s changed after extraction (SHA-256 %s, expected %s)';

class operator TPinnedDllSpec.Initialize(out ADest: TPinnedDllSpec);
begin
  ADest.Compression := TPinnedDllCompression.None;
end;

function StreamSha256(const AStream: TStream): string;
begin
  AStream.Position := 0;
  Result := LowerCase(THashSHA2.GetHashString(AStream, THashSHA2.TSHA2Version.SHA256));
end;

class function TPinnedDll.FileSha256(const AFileName: string): string;
var
  lStream: TFileStream;
begin
  Result := '';
  if not FileExists(AFileName) then
    exit;
  lStream := nil;
  try
    try
      lStream := TFileStream.Create(AFileName, fmOpenRead or fmShareDenyWrite);
      Result := StreamSha256(lStream);
    except
      on E: Exception do
      begin
        // Unreadable (locked, no access) counts as "no match"; the caller extracts its own copy.
        Result := '';
      end;
    end;
  finally
    FreeAndNil(lStream);
  end;
end;

procedure CleanupOld(const AKeep, ABaseName: string);
var
  lFile: string;
begin
  // Extracted copies of earlier versions (fails while another process uses one; then next time).
  for lFile in TDirectory.GetFiles(ExtractFilePath(AKeep), ABaseName + scWildcardSuffix) do
  begin
    if not SameText(lFile, AKeep) then
    begin
      try
        TFile.Delete(lFile);
      except
        on E: Exception do
        begin
          // In use by another instance: left for a later cleanup.
        end;
      end;
    end;
  end;
end;

procedure CopyResource(const ASpec: TPinnedDllSpec; const AOutput: TStream);
var
  lResource: TResourceStream;
  lInput: TZDecompressionStream;
  lBuffer: TBytes;
  lCount: Integer;
begin
  lResource := TResourceStream.Create(HInstance, ASpec.Resource, RT_RCDATA);
  try
    if ASpec.Compression = TPinnedDllCompression.None then
    begin
      AOutput.CopyFrom(lResource, 0);
      exit;
    end;
    // A decompression stream has no size, so CopyFrom(.., 0) cannot be used.
    lInput := TZDecompressionStream.Create(lResource, cGzipWindowBits);
    try
      SetLength(lBuffer, cCopyBufferSize);
      repeat
        lCount := lInput.Read(lBuffer[0], Length(lBuffer));
        if lCount > 0 then
        begin
          AOutput.WriteBuffer(lBuffer[0], lCount);
        end;
      until lCount <= 0;
    finally
      lInput.Free;
    end;
  finally
    lResource.Free;
  end;
end;

function Extract(const ASpec: TPinnedDllSpec; const APath: string; out AError: string): Boolean;
var
  lOutput: TFileStream;
  lTemp: string;
begin
  AError := '';
  if SameText(TPinnedDll.FileSha256(APath), ASpec.Sha256) then
    exit(True);
  lTemp := Format(scTempFormat, [APath, TGUID.NewGuid.ToString]);
  try
    ForceDirectories(ExtractFilePath(APath));
    lOutput := TFileStream.Create(lTemp, fmCreate or fmShareExclusive);
    try
      CopyResource(ASpec, lOutput);
    finally
      FreeAndNil(lOutput);
    end;
    if not MoveFileEx(PChar(lTemp), PChar(APath), MOVEFILE_REPLACE_EXISTING) then
    begin
      AError := SysErrorMessage(GetLastError);
      System.SysUtils.DeleteFile(lTemp);
      // Another instance may just have extracted (and loaded) it: then that file is fine.
      exit(SameText(TPinnedDll.FileSha256(APath), ASpec.Sha256));
    end;
    CleanupOld(APath, ASpec.BaseName);
    Result := True;
  except
    on E: Exception do
    begin
      AError := E.Message;
      if FileExists(lTemp) then
      begin
        System.SysUtils.DeleteFile(lTemp);
      end;
      Result := False;
    end;
  end;
end;

class function TPinnedDll.Load(const ASpec: TPinnedDllSpec; out APath, AError: string): HMODULE;
var
  lFolder: string;
  lFile: THandle;
  lStream: THandleStream;
  lHash: string;
begin
  Result := 0;
  AError := '';
  if ASpec.Sha256 = '' then
  begin
    AError := Format(scNoHash, [ASpec.BaseName]);
    exit;
  end;
  // Installed next to the exe (setup.exe/MSI): only the copy of this build. Checked again below, while held open.
  lFolder := ASpec.InstallFolder;
  if lFolder = '' then
  begin
    lFolder := TAppPaths.ExeDir;
  end;
  APath := TPath.Combine(lFolder, ASpec.BaseName + scDllExtension);
  if not SameText(FileSha256(APath), ASpec.Sha256) then
  begin
    lFolder := ASpec.ExtractFolder;
    if lFolder = '' then
    begin
      lFolder := TPath.Combine(TAppPaths.LocalDataDir(ASpec.AppName), scBinFolder);
    end;
    APath := TPath.Combine(lFolder, Format(scExtractNameFormat, [ASpec.BaseName, Copy(ASpec.Sha256, 1, cHashPrefixLength)]));
    if FindResource(HInstance, PChar(ASpec.Resource), RT_RCDATA) = 0 then
    begin
      AError := Format(scNotEmbedded, [ASpec.BaseName]);
      exit;
    end;
    if not Extract(ASpec, APath, AError) then
      exit;
  end;
  lFile := CreateFile(PChar(APath), GENERIC_READ, FILE_SHARE_READ, nil, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, 0);
  if lFile = INVALID_HANDLE_VALUE then
  begin
    AError := SysErrorMessage(GetLastError);
    exit;
  end;
  try
    lStream := nil;
    try
      lStream := THandleStream.Create(lFile);
      lHash := StreamSha256(lStream);
    finally
      FreeAndNil(lStream);
    end;
    if not SameText(lHash, ASpec.Sha256) then
    begin
      AError := Format(scChanged, [ASpec.BaseName, lHash, ASpec.Sha256]);
      exit;
    end;
    Result := LoadLibraryEx(PChar(APath), 0, cLoadLibrarySearchSystem32);
    if Result = 0 then
    begin
      AError := SysErrorMessage(GetLastError);
    end;
  finally
    CloseHandle(lFile);
  end;
end;

end.
