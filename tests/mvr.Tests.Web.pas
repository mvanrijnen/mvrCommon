unit mvr.Tests.Web;

{ Tests of mvr.Core.Web. }

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TWebTests = class
  public
    [Test]
    procedure MimeTypes;
    [Test]
    procedure BearerTokens;
    [Test]
    procedure DeepJsonIsRefused;
    [Test]
    procedure BracketsInStringsDoNotCount;
  end;

implementation

uses
  System.SysUtils,
  mvr.Core.Web;

procedure TWebTests.MimeTypes;
begin
  Assert.AreEqual('text/html; charset=utf-8', TWebHelper.MimeType('C:\web\index.HTML'));
  Assert.AreEqual('font/woff2', TWebHelper.MimeType('.woff2'));
  Assert.AreEqual(TWebHelper.scUnknownMimeType, TWebHelper.MimeType('file'));
end;

procedure TWebTests.BearerTokens;
begin
  Assert.AreEqual('abc', TWebHelper.BearerToken('Bearer abc'));
  Assert.AreEqual('abc', TWebHelper.BearerToken(' bearer  abc '));
  Assert.AreEqual('', TWebHelper.BearerToken('Basic abc'));
  Assert.AreEqual('', TWebHelper.BearerToken('Bearer'));
  Assert.AreEqual('', TWebHelper.BearerToken(''));
end;

procedure TWebTests.DeepJsonIsRefused;
begin
  Assert.IsFalse(TWebHelper.IsJsonTooDeep(TEncoding.UTF8.GetBytes('[[{}]]'), 3));
  Assert.IsTrue(TWebHelper.IsJsonTooDeep(TEncoding.UTF8.GetBytes('[[[{}]]]'), 3));
  Assert.IsFalse(TWebHelper.IsJsonTooDeep(TEncoding.UTF8.GetBytes('[[],[],[],[]]'), 2), 'side by side is not deep');
  Assert.IsTrue(TWebHelper.IsJsonTooDeep(TEncoding.UTF8.GetBytes(StringOfChar('[', 100000))));
  Assert.IsFalse(TWebHelper.IsJsonTooDeep(nil));
end;

procedure TWebTests.BracketsInStringsDoNotCount;
begin
  Assert.IsFalse(TWebHelper.IsJsonTooDeep(TEncoding.UTF8.GetBytes('["[[[[","\"[[[["]'), 1));
  Assert.IsTrue(TWebHelper.IsJsonTooDeep(TEncoding.UTF8.GetBytes('["\\",[]]'), 1), 'an escaped backslash ends no escape');
end;

initialization
  TDUnitX.RegisterTestFixture(TWebTests);

end.
