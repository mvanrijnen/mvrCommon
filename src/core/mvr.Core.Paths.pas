unit mvr.Core.Paths;

{ File paths of Windows and Unix, by the rules of a given style instead of the system the program runs on.
  Cross-platform (RTL only), and it never touches the disk.

  Origin: new, for AllArr: a service on Windows or in a Linux container that gets paths from programs on the other
  system. TPath and ExtractFileName follow the running system and cannot take such a path apart.

  Rules:
  - Windows is C:\, C:/ or \\server\share; Unix starts with /. Everything else is relative: style Unknown.
  - On Unix a backslash is an ordinary character in a name, so it is never replaced by /.
  - Windows paths compare without case, Unix paths with case. (On Linux without libicu only the letters the C library
    knows are folded.)
  - "." and ".." are resolved in the text, never above the root; symbolic links are not followed. A caller that uses
    IsInside as a security check on existing files must resolve links itself.
  - \foo and C:foo depend on the current drive or folder of a process; they raise EPathError.
  - \\?\C:\ and \\?\UNC\ are read as C:\ and \\. }

interface

uses
  System.Generics.Collections,
  System.SysUtils;

type
  /// <summary>A path that cannot be used: ambiguous, or impossible on the other system.</summary>
  EPathError = class(Exception);

  {$SCOPEDENUMS ON}
  /// <summary>The system a path belongs to; Unknown for a relative path.</summary>
  TPathStyle = (Unknown, Windows, Unix);
  {$SCOPEDENUMS OFF}

  /// <summary>Path routines that take the style as a parameter. Unknown means the style of the running system.</summary>
  TOsPath = class
  public
    /// <summary>The style of the system this program runs on.</summary>
    class function NativeStyle: TPathStyle; static;
    /// <summary>The style of an absolute path; Unknown when it is relative or empty.</summary>
    class function DetectStyle(const APath: string): TPathStyle; static;
    /// <summary>One notation: the separators of the style, no double or trailing ones, "." and ".." resolved.
    /// An empty relative path gives ".".</summary>
    class function Normalize(const APath: string; const AStyle: TPathStyle): string; static;
    /// <summary>AFolder with the relative ARelative below it. Raises EPathError when ARelative is absolute or
    /// leaves AFolder.</summary>
    class function Combine(const AFolder, ARelative: string; const AStyle: TPathStyle): string; static;
    /// <summary>The last name in the path; '' for a root.</summary>
    class function FileName(const APath: string; const AStyle: TPathStyle): string; static;
    /// <summary>The folder that holds APath; a root gives itself.</summary>
    class function Folder(const APath: string; const AStyle: TPathStyle): string; static;
    /// <summary>True when both texts name the same path.</summary>
    class function IsSame(const APath1, APath2: string; const AStyle: TPathStyle): Boolean; static;
    /// <summary>True when APath is AFolder or lies below it, on whole names: /data/tv2 is not inside /data/tv.</summary>
    class function IsInside(const AFolder, APath: string; const AStyle: TPathStyle): Boolean; static;
  end;

  /// <summary>Translates paths between systems by prefix, such as /downloads to \\nas\downloads. The longest
  /// matching prefix wins. Fill it first; after that it may be used by several threads.</summary>
  TPathMapper = class
  private type
    TMapping = record
      FromPrefix: string;
      ToPrefix: string;
    end;
  private
    FMappings: TList<TMapping>;
    function TryTranslate(const APath: string; const AIsReverse: Boolean; out AMapped: string): Boolean;
  public
    /// <summary>Creates a mapper without mappings.</summary>
    constructor Create;
    /// <summary>Frees the list.</summary>
    destructor Destroy; override;
    /// <summary>Adds a mapping; both prefixes must be absolute (else EPathError), each in its own style.</summary>
    procedure Add(const AFromPrefix, AToPrefix: string);
    /// <summary>Translates APath. False (AMapped = APath) when it is relative or no prefix matches. Raises EPathError
    /// when a name in it cannot exist on the other system.</summary>
    function TryMap(const APath: string; out AMapped: string): Boolean;
    /// <summary>The same in the other direction: from a To prefix to its From prefix.</summary>
    function TryMapBack(const APath: string; out AMapped: string): Boolean;
  end;

implementation

uses
  mvr.Core.Lang;

resourcestring
  rsPathDependsOnCurrent = 'Pad hangt af van de huidige schijf of map: %s';
  rsPathNotAbsolute = 'Pad is niet absoluut: %s';
  rsPathLeavesFolder = 'Pad valt buiten de map: %s';
  rsNameNotOnWindows = 'Naam kan niet op Windows: %s';

const
  cWindowsSeparator = '\';
  cUnixSeparator = '/';
  cDriveLength = 2;
  cUncRootNames = 2;
  scCurrent = '.';
  scParent = '..';
  scUncPrefix = '\\';
  scLongPrefix = '\\?\';
  scLongUncPrefix = '\\?\UNC\';
  scInvalidOnWindows = '\/:*?"<>|';
  cFirstPrintable = ' ';

type
  // A path in parts: the root ('' = relative) and the names below it, with '.' and '..' resolved where possible.
  TPathParts = record
    Style: TPathStyle;
    Root: string;
    Names: TArray<string>;
  end;

function HasDrive(const APath: string): Boolean;
begin
  Result := (Length(APath) >= cDriveLength) and CharInSet(APath[1], ['A'..'Z', 'a'..'z']) and (APath[2] = ':');
end;

function IsSeparator(const AChar: Char): Boolean;
begin
  Result := (AChar = cWindowsSeparator) or (AChar = cUnixSeparator);
end;

function IsSameName(const AName1, AName2: string; const AStyle: TPathStyle): Boolean;
begin
  if AStyle = TPathStyle.Windows then
  begin
    Result := AName1.ToUpperInvariant = AName2.ToUpperInvariant;
  end
  else
  begin
    Result := AName1 = AName2;
  end;
end;

// Adds ANames to the names of AParts and resolves '.' and '..'.
procedure AppendNames(var AParts: TPathParts; const ANames: TArray<string>);
var
  lName: string;
  lCount: Integer;
begin
  for lName in ANames do
  begin
    lCount := Length(AParts.Names);
    if (lName = '') or (lName = scCurrent) then
    begin
      continue;
    end;
    if lName <> scParent then
    begin
      AParts.Names := AParts.Names + [lName];
    end
    else if (lCount > 0) and (AParts.Names[lCount - 1] <> scParent) then
    begin
      SetLength(AParts.Names, lCount - 1);
    end
    else if AParts.Root = '' then
    begin
      AParts.Names := AParts.Names + [lName];
    end;
  end;
end;

function SplitWindows(const APath: string): TPathParts;
var
  lPath: string;
  lNames: TArray<string>;
  lRest: TArray<string>;
  lName: string;
  lRootNames: Integer;
begin
  Result := Default(TPathParts);
  Result.Style := TPathStyle.Windows;
  lPath := APath.Replace(cUnixSeparator, cWindowsSeparator);
  if lPath.StartsWith(scLongUncPrefix, True) then
  begin
    lPath := scUncPrefix + lPath.Substring(Length(scLongUncPrefix));
  end
  else if lPath.StartsWith(scLongPrefix) and HasDrive(lPath.Substring(Length(scLongPrefix))) then
  begin
    lPath := lPath.Substring(Length(scLongPrefix));
  end;

  if HasDrive(lPath) then
  begin
    if (Length(lPath) > cDriveLength) and (lPath[cDriveLength + 1] <> cWindowsSeparator) then
    begin
      raise EPathError.CreateFmt(_(rsPathDependsOnCurrent), [APath]);
    end;
    Result.Root := UpperCase(Copy(lPath, 1, cDriveLength));
    AppendNames(Result, lPath.Substring(cDriveLength).Split([cWindowsSeparator]));
    exit;
  end;

  if lPath.StartsWith(scUncPrefix) then
  begin
    // \\server\share together is the root: '..' never goes above it.
    lRootNames := 0;
    lNames := lPath.Split([cWindowsSeparator]);
    lRest := nil;
    for lName in lNames do
    begin
      if lName = '' then
      begin
        continue;
      end;
      if lRootNames < cUncRootNames then
      begin
        if (lName = scParent) or (lName = scCurrent) then
        begin
          raise EPathError.CreateFmt(_(rsPathNotAbsolute), [APath]);
        end;
        Result.Root := Result.Root + cWindowsSeparator + lName;
        Inc(lRootNames);
      end
      else
      begin
        lRest := lRest + [lName];
      end;
    end;
    if lRootNames = 0 then
    begin
      raise EPathError.CreateFmt(_(rsPathNotAbsolute), [APath]);
    end;
    Result.Root := cWindowsSeparator + Result.Root;
    AppendNames(Result, lRest);
    exit;
  end;

  if (lPath <> '') and (lPath[1] = cWindowsSeparator) then
  begin
    raise EPathError.CreateFmt(_(rsPathDependsOnCurrent), [APath]);
  end;
  AppendNames(Result, lPath.Split([cWindowsSeparator]));
end;

function SplitPath(const APath: string; const AStyle: TPathStyle): TPathParts;
var
  lStyle: TPathStyle;
begin
  lStyle := AStyle;
  if lStyle = TPathStyle.Unknown then
  begin
    lStyle := TOsPath.NativeStyle;
  end;
  if lStyle = TPathStyle.Windows then
  begin
    Result := SplitWindows(APath);
    exit;
  end;
  Result := Default(TPathParts);
  Result.Style := TPathStyle.Unix;
  if APath.StartsWith(cUnixSeparator) then
  begin
    Result.Root := cUnixSeparator;
  end;
  AppendNames(Result, APath.Split([cUnixSeparator]));
end;

function JoinPath(const AParts: TPathParts): string;
begin
  if AParts.Style = TPathStyle.Unix then
  begin
    Result := AParts.Root + string.Join(cUnixSeparator, AParts.Names);
  end
  else
  begin
    Result := string.Join(cWindowsSeparator, AParts.Names);
    // A drive always keeps its backslash (C:\); a share without names does not (\\server\share).
    if (AParts.Root <> '') and ((Result <> '') or HasDrive(AParts.Root)) then
    begin
      Result := cWindowsSeparator + Result;
    end;
    Result := AParts.Root + Result;
  end;
  if Result = '' then
  begin
    Result := scCurrent;
  end;
end;

// True when APath is AFolder or lies below it; they must have the same style.
function StartsWithParts(const AFolder, APath: TPathParts): Boolean;
var
  i: Integer;
begin
  Result := False;
  if (AFolder.Style <> APath.Style) or not IsSameName(AFolder.Root, APath.Root, APath.Style)
    or (Length(AFolder.Names) > Length(APath.Names)) then
  begin
    exit;
  end;
  // '..' directly after the folder leaves it (only possible in relative paths).
  if (Length(APath.Names) > Length(AFolder.Names)) and (APath.Names[Length(AFolder.Names)] = scParent) then
  begin
    exit;
  end;
  for i := 0 to High(AFolder.Names) do
  begin
    if not IsSameName(AFolder.Names[i], APath.Names[i], APath.Style) then
    begin
      exit;
    end;
  end;
  Result := True;
end;

procedure CheckNameOnWindows(const AName: string);
var
  lChar: Char;
begin
  for lChar in AName do
  begin
    if (lChar < cFirstPrintable) or (Pos(lChar, scInvalidOnWindows) > 0) then
    begin
      raise EPathError.CreateFmt(_(rsNameNotOnWindows), [AName]);
    end;
  end;
  // Windows silently drops a dot or space at the end, and would open another file.
  if AName.EndsWith('.') or AName.EndsWith(' ') then
  begin
    raise EPathError.CreateFmt(_(rsNameNotOnWindows), [AName]);
  end;
end;

{ TOsPath }

class function TOsPath.NativeStyle: TPathStyle;
begin
  {$IFDEF MSWINDOWS}
  Result := TPathStyle.Windows;
  {$ELSE}
  Result := TPathStyle.Unix;
  {$ENDIF}
end;

class function TOsPath.DetectStyle(const APath: string): TPathStyle;
begin
  Result := TPathStyle.Unknown;
  if HasDrive(APath) then
  begin
    if (Length(APath) = cDriveLength) or IsSeparator(APath[cDriveLength + 1]) then
    begin
      Result := TPathStyle.Windows;
    end;
  end
  else if APath.StartsWith(scUncPrefix) and (Length(APath) > Length(scUncPrefix)) then
  begin
    Result := TPathStyle.Windows;
  end
  else if APath.StartsWith(cUnixSeparator) then
  begin
    Result := TPathStyle.Unix;
  end;
end;

class function TOsPath.Normalize(const APath: string; const AStyle: TPathStyle): string;
begin
  Result := JoinPath(SplitPath(APath, AStyle));
end;

class function TOsPath.Combine(const AFolder, ARelative: string; const AStyle: TPathStyle): string;
var
  lFolder: TPathParts;
  lRelative: TPathParts;
begin
  lFolder := SplitPath(AFolder, AStyle);
  lRelative := SplitPath(ARelative, AStyle);
  if (lRelative.Root <> '') or ((Length(lRelative.Names) > 0) and (lRelative.Names[0] = scParent)) then
  begin
    raise EPathError.CreateFmt(_(rsPathLeavesFolder), [ARelative]);
  end;
  lFolder.Names := lFolder.Names + lRelative.Names;
  Result := JoinPath(lFolder);
end;

class function TOsPath.FileName(const APath: string; const AStyle: TPathStyle): string;
var
  lParts: TPathParts;
begin
  Result := '';
  lParts := SplitPath(APath, AStyle);
  if Length(lParts.Names) > 0 then
  begin
    Result := lParts.Names[High(lParts.Names)];
  end;
end;

class function TOsPath.Folder(const APath: string; const AStyle: TPathStyle): string;
var
  lParts: TPathParts;
begin
  lParts := SplitPath(APath, AStyle);
  AppendNames(lParts, [scParent]);
  Result := JoinPath(lParts);
end;

class function TOsPath.IsSame(const APath1, APath2: string; const AStyle: TPathStyle): Boolean;
var
  lParts1: TPathParts;
  lParts2: TPathParts;
begin
  lParts1 := SplitPath(APath1, AStyle);
  lParts2 := SplitPath(APath2, AStyle);
  Result := (Length(lParts1.Names) = Length(lParts2.Names)) and StartsWithParts(lParts1, lParts2);
end;

class function TOsPath.IsInside(const AFolder, APath: string; const AStyle: TPathStyle): Boolean;
begin
  Result := StartsWithParts(SplitPath(AFolder, AStyle), SplitPath(APath, AStyle));
end;

{ TPathMapper }

constructor TPathMapper.Create;
begin
  inherited Create;
  FMappings := TList<TMapping>.Create;
end;

destructor TPathMapper.Destroy;
begin
  FreeAndNil(FMappings);
  inherited Destroy;
end;

procedure TPathMapper.Add(const AFromPrefix, AToPrefix: string);
var
  lMapping: TMapping;
begin
  if TOsPath.DetectStyle(AFromPrefix) = TPathStyle.Unknown then
  begin
    raise EPathError.CreateFmt(_(rsPathNotAbsolute), [AFromPrefix]);
  end;
  if TOsPath.DetectStyle(AToPrefix) = TPathStyle.Unknown then
  begin
    raise EPathError.CreateFmt(_(rsPathNotAbsolute), [AToPrefix]);
  end;
  lMapping.FromPrefix := TOsPath.Normalize(AFromPrefix, TOsPath.DetectStyle(AFromPrefix));
  lMapping.ToPrefix := TOsPath.Normalize(AToPrefix, TOsPath.DetectStyle(AToPrefix));
  FMappings.Add(lMapping);
end;

function TPathMapper.TryTranslate(const APath: string; const AIsReverse: Boolean; out AMapped: string): Boolean;
var
  lStyle: TPathStyle;
  lPath: TPathParts;
  lPrefix: TPathParts;
  lTarget: TPathParts;
  lMapping: TMapping;
  lFrom: string;
  lTo: string;
  lBestLength: Integer;
  i: Integer;
begin
  Result := False;
  AMapped := APath;
  lStyle := TOsPath.DetectStyle(APath);
  if lStyle = TPathStyle.Unknown then
  begin
    exit;
  end;
  lPath := SplitPath(APath, lStyle);
  lBestLength := -1;
  for lMapping in FMappings do
  begin
    lFrom := lMapping.FromPrefix;
    lTo := lMapping.ToPrefix;
    if AIsReverse then
    begin
      lFrom := lMapping.ToPrefix;
      lTo := lMapping.FromPrefix;
    end;
    lPrefix := SplitPath(lFrom, TOsPath.DetectStyle(lFrom));
    if (Length(lPrefix.Names) > lBestLength) and StartsWithParts(lPrefix, lPath) then
    begin
      lBestLength := Length(lPrefix.Names);
      lTarget := SplitPath(lTo, TOsPath.DetectStyle(lTo));
    end;
  end;
  if lBestLength < 0 then
  begin
    exit;
  end;
  for i := lBestLength to High(lPath.Names) do
  begin
    if (lTarget.Style = TPathStyle.Windows) and (lStyle = TPathStyle.Unix) then
    begin
      CheckNameOnWindows(lPath.Names[i]);
    end;
    lTarget.Names := lTarget.Names + [lPath.Names[i]];
  end;
  AMapped := JoinPath(lTarget);
  Result := True;
end;

function TPathMapper.TryMap(const APath: string; out AMapped: string): Boolean;
begin
  Result := TryTranslate(APath, False, AMapped);
end;

function TPathMapper.TryMapBack(const APath: string; out AMapped: string): Boolean;
begin
  Result := TryTranslate(APath, True, AMapped);
end;

end.
