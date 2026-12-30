unit mvr.Tests.Paths;

{ Tests of mvr.Core.Paths. Every rule is tested for both styles, whatever system the tests run on. }

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TPathTests = class
  public
    [Test]
    procedure DetectsStyle;
    [Test]
    procedure NormalizesWindows;
    [Test]
    procedure NormalizesUnix;
    [Test]
    procedure ParentNeverPassesTheRoot;
    [Test]
    procedure PathsOfTheCurrentDriveAreRefused;
    [Test]
    procedure CombineStaysInsideTheFolder;
    [Test]
    procedure TakesPathsApart;
    [Test]
    procedure ComparesByStyle;
    [Test]
    procedure InsideIsOnWholeNames;
  end;

  [TestFixture]
  TPathMapperTests = class
  public
    [Test]
    procedure MapsBothWays;
    [Test]
    procedure LongestPrefixWins;
    [Test]
    procedure NoMatchKeepsThePath;
    [Test]
    procedure ParentCannotEscapeThePrefix;
    [Test]
    procedure NamesWindowsCannotHaveAreRefused;
    [Test]
    procedure PrefixesMustBeAbsolute;
  end;

implementation

uses
  System.SysUtils,
  mvr.Core.Paths;

const
  cWin = TPathStyle.Windows;
  cUnix = TPathStyle.Unix;

{ TPathTests }

procedure TPathTests.DetectsStyle;
begin
  Assert.IsTrue(TOsPath.DetectStyle('C:\x') = cWin);
  Assert.IsTrue(TOsPath.DetectStyle('c:/x') = cWin);
  Assert.IsTrue(TOsPath.DetectStyle('D:') = cWin);
  Assert.IsTrue(TOsPath.DetectStyle('\\nas\media') = cWin);
  Assert.IsTrue(TOsPath.DetectStyle('/mnt/user') = cUnix);
  Assert.IsTrue(TOsPath.DetectStyle('//double') = cUnix);
  Assert.IsTrue(TOsPath.DetectStyle('') = TPathStyle.Unknown);
  Assert.IsTrue(TOsPath.DetectStyle('a/b') = TPathStyle.Unknown);
  Assert.IsTrue(TOsPath.DetectStyle('C:x') = TPathStyle.Unknown);
  Assert.IsTrue(TOsPath.DetectStyle('\x') = TPathStyle.Unknown);
  Assert.IsTrue(TOsPath.DetectStyle('\\') = TPathStyle.Unknown);
end;

procedure TPathTests.NormalizesWindows;
begin
  Assert.AreEqual('C:\a\b', TOsPath.Normalize('c:/a//b\', cWin));
  Assert.AreEqual('C:\', TOsPath.Normalize('C:', cWin));
  Assert.AreEqual('C:\b', TOsPath.Normalize('C:\a\.\..\b', cWin));
  Assert.AreEqual('\\nas\media', TOsPath.Normalize('\\nas\media\', cWin));
  Assert.AreEqual('\\nas\media\x', TOsPath.Normalize('//nas/media/x', cWin));
  Assert.AreEqual('C:\a', TOsPath.Normalize('\\?\C:\a', cWin));
  Assert.AreEqual('\\nas\media\x', TOsPath.Normalize('\\?\UNC\nas\media\x', cWin));
  Assert.AreEqual('.', TOsPath.Normalize('', cWin));
end;

procedure TPathTests.NormalizesUnix;
begin
  Assert.AreEqual('/a/b', TOsPath.Normalize('/a//b/', cUnix));
  Assert.AreEqual('/', TOsPath.Normalize('/', cUnix));
  Assert.AreEqual('/b', TOsPath.Normalize('/a/./../b', cUnix));
  Assert.AreEqual('/a\b', TOsPath.Normalize('/a\b', cUnix), 'a backslash is part of the name');
  Assert.AreEqual('../b', TOsPath.Normalize('a/../../b', cUnix));
end;

procedure TPathTests.ParentNeverPassesTheRoot;
begin
  Assert.AreEqual('C:\x', TOsPath.Normalize('C:\..\..\x', cWin));
  Assert.AreEqual('\\nas\media\x', TOsPath.Normalize('\\nas\media\..\..\x', cWin));
  Assert.AreEqual('/x', TOsPath.Normalize('/../../x', cUnix));
end;

procedure TPathTests.PathsOfTheCurrentDriveAreRefused;
begin
  Assert.WillRaise(
    procedure
    begin
      TOsPath.Normalize('C:x', cWin);
    end, EPathError);
  Assert.WillRaise(
    procedure
    begin
      TOsPath.Normalize('\x', cWin);
    end, EPathError);
  Assert.WillRaise(
    procedure
    begin
      TOsPath.Normalize('\\nas\..\x', cWin);
    end, EPathError);
end;

procedure TPathTests.CombineStaysInsideTheFolder;
begin
  Assert.AreEqual('C:\a\b\c', TOsPath.Combine('C:\a\', 'b/c', cWin));
  Assert.AreEqual('/a/c', TOsPath.Combine('/a', 'b/../c', cUnix));
  Assert.AreEqual('/a', TOsPath.Combine('/a', '', cUnix));
  Assert.WillRaise(
    procedure
    begin
      TOsPath.Combine('/a', 'b/../../c', cUnix);
    end, EPathError);
  Assert.WillRaise(
    procedure
    begin
      TOsPath.Combine('/a', '/etc', cUnix);
    end, EPathError);
  Assert.WillRaise(
    procedure
    begin
      TOsPath.Combine('C:\a', 'D:\b', cWin);
    end, EPathError);
end;

procedure TPathTests.TakesPathsApart;
begin
  Assert.AreEqual('film.mkv', TOsPath.FileName('\\nas\media\film.mkv', cWin));
  Assert.AreEqual('a\b.mkv', TOsPath.FileName('/data/a\b.mkv', cUnix));
  Assert.AreEqual('', TOsPath.FileName('C:\', cWin));
  Assert.AreEqual('/data', TOsPath.Folder('/data/film.mkv', cUnix));
  Assert.AreEqual('C:\', TOsPath.Folder('C:\film.mkv', cWin));
  Assert.AreEqual('\\nas\media', TOsPath.Folder('\\nas\media', cWin));
end;

procedure TPathTests.ComparesByStyle;
begin
  Assert.IsTrue(TOsPath.IsSame('C:\Films\'#$00C9't'#$00E9, 'c:/films/'#$00E9'T'#$00C9'/', cWin));
  Assert.IsFalse(TOsPath.IsSame('/Films', '/films', cUnix));
  Assert.IsTrue(TOsPath.IsSame('/films/', '/films', cUnix));
  Assert.IsFalse(TOsPath.IsSame('/films', '/films/a', cUnix));
end;

procedure TPathTests.InsideIsOnWholeNames;
begin
  Assert.IsTrue(TOsPath.IsInside('/data/tv', '/data/tv/show', cUnix));
  Assert.IsTrue(TOsPath.IsInside('/data/tv', '/data/tv', cUnix));
  Assert.IsTrue(TOsPath.IsInside('/', '/etc', cUnix));
  Assert.IsFalse(TOsPath.IsInside('/data/tv', '/data/tv2', cUnix));
  Assert.IsFalse(TOsPath.IsInside('/data/tv', '/data', cUnix));
  Assert.IsFalse(TOsPath.IsInside('/data', '/data/../etc', cUnix));
  Assert.IsFalse(TOsPath.IsInside('data', '../data', cUnix));
  Assert.IsFalse(TOsPath.IsInside('.', '../x', cUnix));
  Assert.IsTrue(TOsPath.IsInside('c:\DATA', 'C:\data\x', cWin));
  Assert.IsFalse(TOsPath.IsInside('C:\data', 'D:\data\x', cWin));
end;

{ TPathMapperTests }

procedure TPathMapperTests.MapsBothWays;
var
  lMapper: TPathMapper;
  lMapped: string;
begin
  lMapper := TPathMapper.Create;
  try
    lMapper.Add('/downloads/', '\\nas\share\downloads');
    lMapper.Add('D:\Media', '/mnt/user/media');
    Assert.IsTrue(lMapper.TryMap('/downloads/tv/a.mkv', lMapped));
    Assert.AreEqual('\\nas\share\downloads\tv\a.mkv', lMapped);
    Assert.IsTrue(lMapper.TryMap('d:/media/Film/b.mkv', lMapped));
    Assert.AreEqual('/mnt/user/media/Film/b.mkv', lMapped);
    Assert.IsTrue(lMapper.TryMap('/downloads', lMapped));
    Assert.AreEqual('\\nas\share\downloads', lMapped);
    Assert.IsTrue(lMapper.TryMapBack('/mnt/user/media/Film/b.mkv', lMapped));
    Assert.AreEqual('D:\Media\Film\b.mkv', lMapped);
  finally
    lMapper.Free;
  end;
end;

procedure TPathMapperTests.LongestPrefixWins;
var
  lMapper: TPathMapper;
  lMapped: string;
begin
  lMapper := TPathMapper.Create;
  try
    lMapper.Add('/data', '/a');
    lMapper.Add('/data/tv', '/b');
    lMapper.Add('/', '/c');
    Assert.IsTrue(lMapper.TryMap('/data/tv/x', lMapped));
    Assert.AreEqual('/b/x', lMapped);
    Assert.IsTrue(lMapper.TryMap('/data/tv2/x', lMapped));
    Assert.AreEqual('/a/tv2/x', lMapped);
    Assert.IsTrue(lMapper.TryMap('/etc', lMapped));
    Assert.AreEqual('/c/etc', lMapped);
  finally
    lMapper.Free;
  end;
end;

procedure TPathMapperTests.NoMatchKeepsThePath;
var
  lMapper: TPathMapper;
  lMapped: string;
begin
  lMapper := TPathMapper.Create;
  try
    lMapper.Add('/data', 'D:\');
    Assert.IsFalse(lMapper.TryMap('/other//x', lMapped));
    Assert.AreEqual('/other//x', lMapped);
    Assert.IsFalse(lMapper.TryMap('data/x', lMapped));
    Assert.AreEqual('data/x', lMapped);
  finally
    lMapper.Free;
  end;
end;

procedure TPathMapperTests.ParentCannotEscapeThePrefix;
var
  lMapper: TPathMapper;
  lMapped: string;
begin
  lMapper := TPathMapper.Create;
  try
    lMapper.Add('/data', 'D:\data');
    Assert.IsFalse(lMapper.TryMap('/data/../etc/passwd', lMapped));
  finally
    lMapper.Free;
  end;
end;

procedure TPathMapperTests.NamesWindowsCannotHaveAreRefused;
var
  lMapper: TPathMapper;
  lName: string;
begin
  lMapper := TPathMapper.Create;
  try
    lMapper.Add('/data', 'D:\data');
    for lName in TArray<string>.Create('a\..\..\b', 'a:b', 'a?', 'dot.', 'space ', 'x'#9) do
    begin
      Assert.WillRaise(
        procedure
        var
          lMapped: string;
        begin
          lMapper.TryMap('/data/' + lName, lMapped);
        end, EPathError, lName);
    end;
  finally
    lMapper.Free;
  end;
end;

procedure TPathMapperTests.PrefixesMustBeAbsolute;
var
  lMapper: TPathMapper;
begin
  lMapper := TPathMapper.Create;
  try
    Assert.WillRaise(
      procedure
      begin
        lMapper.Add('data', '/x');
      end, EPathError);
    Assert.WillRaise(
      procedure
      begin
        lMapper.Add('/data', '');
      end, EPathError);
  finally
    lMapper.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TPathTests);
  TDUnitX.RegisterTestFixture(TPathMapperTests);

end.
