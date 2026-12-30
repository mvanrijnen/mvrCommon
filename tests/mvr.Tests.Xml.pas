unit mvr.Tests.Xml;

{ Tests of mvr.Core.Xml. }

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TXmlTests = class
  public
    [Test]
    procedure ReadsAFeed;
    [Test]
    procedure DecodesEntities;
    [Test]
    [TestCase('empty', '')]
    [TestCase('no xml', 'hello')]
    [TestCase('not closed', '<a><b></b>')]
    [TestCase('wrong order', '<a><b></a></b>')]
    [TestCase('open tag', '<a')]
    [TestCase('open attribute', '<a b="1')]
    [TestCase('no value', '<a b></a>')]
    [TestCase('no quotes', '<a b=1/>')]
    [TestCase('open comment', '<a><!-- </a>')]
    [TestCase('open cdata', '<a><![CDATA[ </a>')]
    [TestCase('doctype', '<!DOCTYPE a [<!ENTITY x "y">]><a>&x;</a>')]
    procedure RefusesWhatIsNotReadable(const AText: string);
    [Test]
    procedure LimitsTheDepth;
    [Test]
    [TestCase('offset', 'Wed#44 30 Dec 2026 12:34:56 +0100|2026-12-30T11:34:56.000Z', '|')]
    [TestCase('GMT', 'Wed#44 30 Dec 2026 12:34:56 GMT|2026-12-30T12:34:56.000Z', '|')]
    [TestCase('no day, short year', '5 Jan 26 01:02 -0530|2026-01-05T06:32:00.000Z', '|')]
    [TestCase('zone name', 'Thu#44 31 Dec 2026 20:00:00 EST|2027-01-01T01:00:00.000Z', '|')]
    [TestCase('no date', 'yesterday|', '|')]
    [TestCase('no such day', '31 Feb 2026 10:00:00 GMT|', '|')]
    [TestCase('no such offset', '3 Feb 2026 10:00:00 +9900|', '|')]
    [TestCase('empty', '|', '|')]
    procedure ReadsRfc822Dates(const AText, AExpected: string);
  end;

implementation

uses
  System.Character,
  System.StrUtils,
  System.SysUtils,
  mvr.Core.Time,
  mvr.Core.Xml;

procedure TXmlTests.ReadsAFeed;
const
  scFeed =
    '''
    <?xml version="1.0" encoding="UTF-8"?>
    <!-- a > b -->
    <rss version='2.0' xmlns:newznab="http://x/">
      <channel>
        <atom:link href="self" />
        <item>
          <title> One &amp; two </title>
          <link>http://x/?a=1&amp;b=2</link>
          <description><![CDATA[<b>bold</b> & more]]></description>
          <newznab:attr name="size" value="10"/>
          <newznab:attr name="note" value="a > b"/>
        </item>
        <item/>
      </channel>
    </rss>
    ''';
var
  lRoot: TXmlNode;
  lItem: TXmlNode;
begin
  lRoot := TXml.Parse(#$FEFF + scFeed);
  try
    Assert.AreEqual('rss', lRoot.Name);
    Assert.AreEqual('2.0', lRoot.Attribute('version'));
    Assert.AreEqual(3, Integer(lRoot.Find('channel').Children.Count));
    Assert.AreEqual('link', lRoot.Find('channel').Children[0].LocalName);
    Assert.AreEqual('', lRoot.Find('channel').ChildText('link'));
    lItem := lRoot.Find('channel').Find('item');
    Assert.AreEqual('One & two', lItem.ChildText('title'));
    Assert.AreEqual('http://x/?a=1&b=2', lItem.ChildText('link'));
    Assert.AreEqual('<b>bold</b> & more', lItem.ChildText('description'));
    Assert.AreEqual('a > b', lItem.Children[4].Attribute('value'));
    Assert.AreEqual('attr', lItem.Children[4].LocalName);
    Assert.AreEqual('', lItem.Attribute('missing'));
    Assert.IsNull(lItem.Find('attr'));
  finally
    FreeAndNil(lRoot);
  end;
end;

procedure TXmlTests.DecodesEntities;
var
  lRoot: TXmlNode;
begin
  lRoot := TXml.Parse('<a t="&quot;&apos;">&lt;&gt;&#65;&#x42;&#x1F600; AT&T &nbsp; &#0; &#xD800; &amp;amp; &</a>');
  try
    Assert.AreEqual('"''', lRoot.Attribute('t'));
    Assert.AreEqual('<>AB' + Char.ConvertFromUtf32($1F600) + ' AT&T &nbsp; &#0; &#xD800; &amp; &', lRoot.Text);
  finally
    FreeAndNil(lRoot);
  end;
end;

procedure TXmlTests.RefusesWhatIsNotReadable(const AText: string);
begin
  Assert.WillRaise(
    procedure
    begin
      TXml.Parse(AText).Free;
    end, EXmlError);
end;

procedure TXmlTests.LimitsTheDepth;
begin
  TXml.Parse(DupeString('<a>', TXml.cMaxDepth) + DupeString('</a>', TXml.cMaxDepth)).Free;
  RefusesWhatIsNotReadable(DupeString('<a>', TXml.cMaxDepth + 1) + DupeString('</a>', TXml.cMaxDepth + 1));
end;

procedure TXmlTests.ReadsRfc822Dates(const AText, AExpected: string);
var
  lUtc: TDateTime;
  lText: string;
begin
  // A comma would split the test case.
  lText := AText.Replace('#44', ',');
  Assert.AreEqual(AExpected <> '', TryRfc822ToUtc(lText, lUtc));
  if AExpected <> '' then
  begin
    Assert.AreEqual(AExpected, ToIso8601Utc(lUtc));
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TXmlTests);

end.
