unit mvr.Tests.Security;

{ Tests of the security units: Crypto, Url, AuthThrottle, PinnedDll. The PinnedDll tests extract the test resources
  of PinnedDllTest.rc (not a DLL, so LoadLibrary fails after the hash check) to a temporary folder. }

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TCryptoTests = class
  public
    [Test]
    procedure Pbkdf2MatchesRfc7914Vectors;
    [Test]
    procedure Pbkdf2LongerKeySpansBlocks;
    [Test]
    procedure Pbkdf2NeedsAtLeastOneIteration;
    [Test]
    procedure RandomBytesDiffer;
    [Test]
    procedure Sha256OfAbc;
    [Test]
    procedure ConstantTimeCompare;
    [Test]
    procedure WipeClears;
  end;

  [TestFixture]
  TUrlTests = class
  public
    [Test]
    [TestCase('plain', 'https://github.com/a,github.com')]
    [TestCase('port', 'https://Example.com:8443/a,example.com')]
    [TestCase('userinfo', 'https://github.com@evil.example/a,evil.example')]
    [TestCase('ipv6', 'https://[::1]:80/,[::1]')]
    [TestCase('noscheme', 'host.lan/x,host.lan')]
    procedure Host(const AUrl, AExpected: string);
    [Test]
    procedure SafeHttpsUrl;
    [Test]
    procedure HostOrSubdomain;
    [Test]
    [TestCase('loop', '127.0.0.1,True')]
    [TestCase('ten', '10.1.2.3,True')]
    [TestCase('172low', '172.16.0.1,True')]
    [TestCase('172out', '172.32.0.1,False')]
    [TestCase('192', '192.168.1.1,True')]
    [TestCase('linklocal', '169.254.1.1,True')]
    [TestCase('cgnat', '100.64.0.1,True')]
    [TestCase('public', '8.8.8.8,False')]
    [TestCase('v6loop', '::1,True')]
    [TestCase('v6ula', 'fd12:3456::1,True')]
    [TestCase('v6link', 'fe80::1,True')]
    [TestCase('v6public', '2001:db8::1,False')]
    [TestCase('mapped', '::ffff:192.168.1.1,True')]
    [TestCase('leadingzero', '010.0.0.1,False')]
    [TestCase('thisnet', '0.0.0.0,True')]
    [TestCase('cgnathigh', '100.127.255.255,True')]
    [TestCase('cgnatabove', '100.128.0.1,False')]
    [TestCase('cgnatbelow', '100.63.255.255,False')]
    [TestCase('bracketed', '[::1],True')]
    [TestCase('unspecified', '::,True')]
    [TestCase('v6loopexpanded', '0:0:0:0:0:0:0:1,True')]
    [TestCase('v6linkzone', 'fe80::1%eth0,True')]
    [TestCase('v6linkhigh', 'febf::1,True')]
    [TestCase('v6linkabove', 'fec0::1,False')]
    [TestCase('v6ulafc', 'FC00::1,True')]
    [TestCase('mappedpublic', '::ffff:8.8.8.8,False')]
    [TestCase('mappedhex', '::FFFF:c0a8:0105,True')]
    [TestCase('mappedcgnat', '::ffff:100.100.1.1,True')]
    [TestCase('toomanygroups', '1:2:3:4:5:6:7:8:9,False')]
    [TestCase('badhex', 'fc00:zz::1,False')]
    [TestCase('twocompressed', 'fc00::1::2,False')]
    [TestCase('name', 'nas.lan,False')]
    [TestCase('empty', ',False')]
    [TestCase('octet256', '256.1.1.1,False')]
    procedure PrivateAddress(const AAddress: string; const AExpected: Boolean);
    [Test]
    procedure IpLiteral;
    [Test]
    procedure ParseIPv6;
  end;

  [TestFixture]
  TPinnedDllTests = class
  private
    FDir: string;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;
    [Test]
    procedure ExtractsGzipResource;
    [Test]
    procedure ExtractsPlainResource;
    [Test]
    procedure RefusesWrongHash;
    [Test]
    procedure ReportsMissingResource;
  end;

  [TestFixture]
  TAuthThrottleTests = class
  private
    FNowMs: UInt64;
  public
    [Setup]
    procedure Setup;
    [Test]
    procedure LocksOutAfterMaxFailures;
    [Test]
    procedure LockoutEnds;
    [Test]
    procedure SuccessClearsCounterButNotLockout;
    [Test]
    procedure WindowExpires;
    [Test]
    procedure ForwardedForOnlyFromTrustedProxy;
    [Test]
    procedure EveryForwardedHopMustBeLocal;
    [Test]
    procedure ProxyNotationAndPortsDoNotMatter;
    [Test]
    procedure FullTableLocksOutUntrackedKeys;
    [Test]
    procedure IPv6IsKeyedBySlash64;
    [Test]
    procedure MappedIPv4IsKeyedAsIPv4;
    [Test]
    procedure FullTableNeverDropsBlockedKeys;
  end;

implementation

uses
  Winapi.Windows,
  System.IOUtils,
  System.SysUtils,
  mvr.Core.AuthThrottle,
  mvr.Core.Crypto,
  mvr.Core.Url,
  mvr.Win.PinnedDll;

{$R 'PinnedDllTest.res' 'PinnedDllTest.rc'}

const
  // SHA-256 of tests\data\pinned-test.bin (also the content of pinned-test.bin.gz).
  scPinnedTestSha256 = 'dbf128c3aad4e3cb71ef77c66944844b8c982153907392b148c1a8f4a39de634';

function PinnedSpec(const ADir, AResource, ABaseName, ASha256: string; const ACompression: TPinnedDllCompression): TPinnedDllSpec;
begin
  Result.Resource := AResource;
  Result.BaseName := ABaseName;
  Result.Sha256 := ASha256;
  Result.InstallFolder := ADir;
  Result.ExtractFolder := TPath.Combine(ADir, 'bin');
  Result.AppName := 'mvrCommonTests';
  Result.Compression := ACompression;
end;

{ TPinnedDllTests }

procedure TPinnedDllTests.Setup;
begin
  FDir := TPath.Combine(TPath.GetTempPath, 'mvrCommonTests-' + TGUID.NewGuid.ToString);
  ForceDirectories(FDir);
end;

procedure TPinnedDllTests.TearDown;
begin
  TDirectory.Delete(FDir, True);
end;

procedure TPinnedDllTests.ExtractsGzipResource;
var
  lModule: HMODULE;
  lPath: string;
  lError: string;
begin
  lModule := TPinnedDll.Load(PinnedSpec(FDir, 'MVR_TEST_PINNED_GZ', 'pinnedGz', scPinnedTestSha256, TPinnedDllCompression.Gzip), lPath, lError);
  Assert.AreEqual(NativeUInt(0), NativeUInt(lModule), 'a text file is no DLL');
  Assert.AreEqual(TPath.Combine(FDir, 'bin\pinnedGz-' + Copy(scPinnedTestSha256, 1, 16) + '.dll'), lPath);
  Assert.AreEqual(scPinnedTestSha256, TPinnedDll.FileSha256(lPath));
  Assert.IsFalse(lError.Contains('changed'), lError);
end;

procedure TPinnedDllTests.ExtractsPlainResource;
var
  lPath: string;
  lError: string;
begin
  TPinnedDll.Load(PinnedSpec(FDir, 'MVR_TEST_PINNED', 'pinnedPlain', scPinnedTestSha256, TPinnedDllCompression.None), lPath, lError);
  Assert.AreEqual(scPinnedTestSha256, TPinnedDll.FileSha256(lPath));
end;

procedure TPinnedDllTests.RefusesWrongHash;
var
  lModule: HMODULE;
  lPath: string;
  lError: string;
begin
  lModule := TPinnedDll.Load(PinnedSpec(FDir, 'MVR_TEST_PINNED_GZ', 'pinnedWrong', StringOfChar('0', 64), TPinnedDllCompression.Gzip), lPath, lError);
  Assert.AreEqual(NativeUInt(0), NativeUInt(lModule));
  Assert.Contains(lError, 'changed after extraction');
end;

procedure TPinnedDllTests.ReportsMissingResource;
var
  lPath: string;
  lError: string;
begin
  TPinnedDll.Load(PinnedSpec(FDir, 'MVR_TEST_MISSING', 'pinnedMissing', scPinnedTestSha256, TPinnedDllCompression.None), lPath, lError);
  Assert.Contains(lError, 'is not embedded');
end;

{ TCryptoTests }

procedure TCryptoTests.Pbkdf2MatchesRfc7914Vectors;
var
  lSalt: TBytes;
begin
  lSalt := TEncoding.UTF8.GetBytes('salt');
  Assert.AreEqual('120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b',
    TCrypto.ToHex(TCrypto.Pbkdf2Sha256('password', lSalt, 1)));
  Assert.AreEqual('ae4d0c95af6b46d32d0adff928f06dd02a303f8ef3c251dfd6e2d85a95474c43',
    TCrypto.ToHex(TCrypto.Pbkdf2Sha256('password', lSalt, 2)));
  Assert.AreEqual('c5e478d59288c841aa530db6845c4c8d962893a001ce4e11a4963873aa98134a',
    TCrypto.ToHex(TCrypto.Pbkdf2Sha256('password', lSalt, 4096)));
end;

procedure TCryptoTests.Pbkdf2LongerKeySpansBlocks;
var
  lKey: TBytes;
begin
  // RFC 7914 section 11: P="passwd", S="salt", c=1, dkLen=64.
  lKey := TCrypto.Pbkdf2Sha256('passwd', TEncoding.UTF8.GetBytes('salt'), 1, 64);
  Assert.AreEqual('55ac046e56e3089fec1691c22544b605f94185216dde0465e68b9d57c20dacbc'
    + '49ca9cccf179b645991664b39d77ef317c71b845b1e30bd509112041d3a19783', TCrypto.ToHex(lKey));
end;

procedure TCryptoTests.Pbkdf2NeedsAtLeastOneIteration;
begin
  Assert.WillRaise(
    procedure
    begin
      TCrypto.Pbkdf2Sha256('password', nil, 0);
    end, ECryptoError);
  Assert.WillRaise(
    procedure
    begin
      TCrypto.Pbkdf2Sha256('password', nil, -1);
    end, ECryptoError);
end;

procedure TCryptoTests.RandomBytesDiffer;
var
  lFirst: TBytes;
  lSecond: TBytes;
begin
  lFirst := TCrypto.SecureRandomBytes(32);
  lSecond := TCrypto.SecureRandomBytes(32);
  Assert.AreEqual(32, Integer(Length(lFirst)));
  Assert.IsFalse(TCrypto.IsSameBytes(lFirst, lSecond));
  Assert.AreEqual(64, TCrypto.SecureRandomHex(32).Length);
end;

procedure TCryptoTests.Sha256OfAbc;
begin
  Assert.AreEqual('ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad', TCrypto.Sha256Hex('abc'));
  Assert.AreEqual('ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
    TCrypto.Sha256Hex(TEncoding.UTF8.GetBytes('abc')));
end;

procedure TCryptoTests.ConstantTimeCompare;
begin
  Assert.IsTrue(TCrypto.IsSameText('geheim', 'geheim'));
  Assert.IsFalse(TCrypto.IsSameText('geheim', 'geheiM'));
  Assert.IsFalse(TCrypto.IsSameText('geheim', 'geheim2'));
  Assert.IsFalse(TCrypto.IsSameText('', 'x'));
  Assert.IsTrue(TCrypto.IsSameText('', ''));
end;

procedure TCryptoTests.WipeClears;
var
  lBytes: TBytes;
  lText: string;
  lShared: string;
begin
  lBytes := TBytes.Create(1, 2, 3);
  TCrypto.WipeBytes(lBytes);
  Assert.AreEqual(0, Integer(Length(lBytes)));
  lShared := 'geheim' + IntToStr(42);
  lText := lShared;
  TCrypto.WipeString(lText);
  Assert.AreEqual('', lText);
  Assert.AreEqual('geheim42', lShared, 'a shared buffer must not be overwritten');
end;

{ TUrlTests }

procedure TUrlTests.Host(const AUrl, AExpected: string);
begin
  Assert.AreEqual(AExpected, TUrl.Host(AUrl));
end;

procedure TUrlTests.SafeHttpsUrl;
begin
  Assert.IsTrue(TUrl.IsSafeHttpsUrl('https://github.com/mvanrijnen/x/releases/tag/v1'));
  Assert.IsFalse(TUrl.IsSafeHttpsUrl('http://github.com/'));
  Assert.IsFalse(TUrl.IsSafeHttpsUrl('https://github.com/a b'));
  Assert.IsFalse(TUrl.IsSafeHttpsUrl('https://user@github.com/'));
  Assert.IsFalse(TUrl.IsSafeHttpsUrl('https://github.com/"&calc'));
  Assert.IsFalse(TUrl.IsSafeHttpsUrl('file:///c:/windows/system32/calc.exe'));
end;

procedure TUrlTests.HostOrSubdomain;
begin
  Assert.IsTrue(TUrl.IsHostOrSubdomain('https://objects.githubusercontent.com/x', 'githubusercontent.com'));
  Assert.IsTrue(TUrl.IsHostOrSubdomain('https://GitHub.com/x', 'github.com'));
  Assert.IsFalse(TUrl.IsHostOrSubdomain('https://evilgithub.com/x', 'github.com'));
  Assert.IsFalse(TUrl.IsHostOrSubdomain('https://evil.example\@github.com/', 'github.com'),
    'a backslash ends the host');
  Assert.IsFalse(TUrl.IsHostOrSubdomain('evil.example/?u=https://github.com/x', 'github.com'), 'a URL in the query');
end;

procedure TUrlTests.PrivateAddress(const AAddress: string; const AExpected: Boolean);
begin
  Assert.AreEqual(AExpected, TUrl.IsPrivateAddress(AAddress));
end;

procedure TUrlTests.IpLiteral;
begin
  Assert.IsTrue(TUrl.IsIpLiteral('10.0.0.1'), 'IPv4');
  Assert.IsTrue(TUrl.IsIpLiteral('[2001:db8::1]'), 'bracketed IPv6');
  Assert.IsTrue(TUrl.IsIpLiteral('::ffff:1.2.3.4'), 'IPv4 tail');
  Assert.IsFalse(TUrl.IsIpLiteral('0177.0.0.1'), '0177 = 127 in octal');
  Assert.IsFalse(TUrl.IsIpLiteral('10.010.0.1'), '010 = 8 in octal');
  Assert.IsFalse(TUrl.IsIpLiteral('1.2.3'), 'three parts');
  Assert.IsFalse(TUrl.IsIpLiteral('example.com'), 'a name');
  Assert.IsFalse(TUrl.IsIpLiteral('12345::1'), 'five hex digits');
end;

procedure TUrlTests.ParseIPv6;
var
  lWords: TArray<Word>;
  lOctets: TArray<Byte>;
begin
  Assert.IsTrue(TUrl.TryParseIPv6('2001:db8::7', lWords));
  Assert.AreEqual(8, Integer(Length(lWords)));
  Assert.AreEqual(Integer($2001), Integer(lWords[0]));
  Assert.AreEqual(0, Integer(lWords[2]));
  Assert.AreEqual(7, Integer(lWords[7]));
  Assert.IsTrue(TUrl.TryParseIPv6('::ffff:192.168.1.5', lWords));
  Assert.IsTrue(TUrl.TryMappedIPv4(lWords, lOctets));
  Assert.AreEqual(192, Integer(lOctets[0]));
  Assert.AreEqual(5, Integer(lOctets[3]));
  Assert.IsTrue(TUrl.TryParseIPv6('2001:db8::1', lWords));
  Assert.IsFalse(TUrl.TryMappedIPv4(lWords, lOctets), 'not mapped');
  Assert.IsFalse(TUrl.TryParseIPv6('1:2:3:4:5:6:7', lWords), 'seven groups without ::');
  Assert.IsFalse(TUrl.TryParseIPv6('1:2:3:4::5:6:7:8', lWords), ':: must stand for at least one group');
end;

{ TAuthThrottleTests }

procedure TAuthThrottleTests.Setup;
begin
  FNowMs := 1000000;
end;

function NewThrottle(const ATest: TAuthThrottleTests; const AMaxEntries: Integer = 0): TAuthThrottle;
begin
  Result := TAuthThrottle.Create(3, 60, 120, AMaxEntries,
    function: UInt64
    begin
      Result := ATest.FNowMs;
    end);
end;

procedure TAuthThrottleTests.LocksOutAfterMaxFailures;
var
  lThrottle: TAuthThrottle;
  lRetry: Integer;
begin
  lThrottle := NewThrottle(Self);
  try
    lThrottle.RegisterFailure('k');
    lThrottle.RegisterFailure('k');
    Assert.IsFalse(lThrottle.IsBlocked('k', lRetry));
    lThrottle.RegisterFailure('k');
    Assert.IsTrue(lThrottle.IsBlocked('k', lRetry));
    Assert.AreEqual(120, lRetry);
    Assert.IsFalse(lThrottle.IsBlocked('other', lRetry));
  finally
    lThrottle.Free;
  end;
end;

procedure TAuthThrottleTests.LockoutEnds;
var
  lThrottle: TAuthThrottle;
  lRetry: Integer;
begin
  lThrottle := NewThrottle(Self);
  try
    lThrottle.RegisterFailure('k');
    lThrottle.RegisterFailure('k');
    lThrottle.RegisterFailure('k');
    Inc(FNowMs, 119500);
    Assert.IsTrue(lThrottle.IsBlocked('k', lRetry));
    Assert.AreEqual(1, lRetry);
    Inc(FNowMs, 500);
    Assert.IsFalse(lThrottle.IsBlocked('k', lRetry));
  finally
    lThrottle.Free;
  end;
end;

procedure TAuthThrottleTests.SuccessClearsCounterButNotLockout;
var
  lThrottle: TAuthThrottle;
  lRetry: Integer;
begin
  lThrottle := NewThrottle(Self);
  try
    lThrottle.RegisterFailure('k');
    lThrottle.RegisterFailure('k');
    lThrottle.RegisterSuccess('k');
    lThrottle.RegisterFailure('k');
    Assert.IsFalse(lThrottle.IsBlocked('k', lRetry), 'the counter was cleared');
    lThrottle.RegisterFailure('k');
    lThrottle.RegisterFailure('k');
    Assert.IsTrue(lThrottle.IsBlocked('k', lRetry));
    lThrottle.RegisterSuccess('k');
    Assert.IsTrue(lThrottle.IsBlocked('k', lRetry), 'a running lockout stays');
  finally
    lThrottle.Free;
  end;
end;

procedure TAuthThrottleTests.WindowExpires;
var
  lThrottle: TAuthThrottle;
  lRetry: Integer;
begin
  lThrottle := NewThrottle(Self);
  try
    lThrottle.RegisterFailure('k');
    lThrottle.RegisterFailure('k');
    Inc(FNowMs, 61000);
    lThrottle.RegisterFailure('k');
    Assert.IsFalse(lThrottle.IsBlocked('k', lRetry));
  finally
    lThrottle.Free;
  end;
end;

procedure TAuthThrottleTests.ForwardedForOnlyFromTrustedProxy;
var
  lThrottle: TAuthThrottle;
begin
  lThrottle := NewThrottle(Self);
  try
    Assert.AreEqual('10.0.0.5', lThrottle.ClientAddress('10.0.0.5', '1.2.3.4'), 'untrusted peer: header ignored');
    lThrottle.TrustedProxies := ['10.0.0.5', '10.0.0.6'];
    Assert.AreEqual('1.2.3.4', lThrottle.ClientAddress('10.0.0.5', '9.9.9.9, 1.2.3.4'), 'right-most untrusted hop');
    Assert.AreEqual('1.2.3.4', lThrottle.ClientAddress('10.0.0.5', '1.2.3.4, 10.0.0.6'), 'trusted hops are skipped');
    Assert.IsFalse(lThrottle.IsLocalClient('10.0.0.5', '8.8.8.8'));
    lThrottle.TrustedProxies := [];
    Assert.IsFalse(lThrottle.IsLocalClient('192.168.1.10', '8.8.8.8'), 'untrusted LAN proxy forwarding for a public client');
    Assert.IsTrue(lThrottle.IsLocalClient('192.168.1.10', ''));
  finally
    lThrottle.Free;
  end;
end;

procedure TAuthThrottleTests.EveryForwardedHopMustBeLocal;
var
  lThrottle: TAuthThrottle;
begin
  lThrottle := NewThrottle(Self);
  try
    Assert.IsFalse(lThrottle.IsLocalClient('10.0.0.5', '8.8.8.8, 10.0.0.6'), 'two untrusted proxies');
    Assert.IsTrue(lThrottle.IsLocalClient('10.0.0.5', '192.168.1.20, , 10.0.0.6'), 'LAN client behind two proxies');
    lThrottle.TrustedProxies := ['10.0.0.5'];
    Assert.IsFalse(lThrottle.IsLocalClient('10.0.0.5', '8.8.8.8, 10.0.0.6'), 'only the outer proxy is trusted');
    Assert.IsTrue(lThrottle.IsLocalClient('10.0.0.5', '192.168.1.20'), 'trusted proxy with a LAN client');
    Assert.IsTrue(lThrottle.IsLocalClient('10.0.0.5', ''), 'the proxy itself');
    lThrottle.TrustedProxies := ['10.0.0.5', '10.0.0.6'];
    Assert.IsFalse(lThrottle.IsLocalClient('10.0.0.5', '8.8.8.8, 10.0.0.6'), 'both trusted, internet client');
    Assert.IsFalse(lThrottle.IsLocalClient('8.8.8.8', '192.168.1.20'), 'forged header from outside');
  finally
    lThrottle.Free;
  end;
end;

procedure TAuthThrottleTests.ProxyNotationAndPortsDoNotMatter;
var
  lThrottle: TAuthThrottle;
begin
  lThrottle := NewThrottle(Self);
  try
    lThrottle.TrustedProxies := ['10.0.0.5', '2001:db8::1'];
    Assert.AreEqual('8.8.8.8', lThrottle.ClientAddress('::ffff:10.0.0.5', '8.8.8.8'), 'dual-stack socket');
    Assert.AreEqual('8.8.8.8', lThrottle.ClientAddress('2001:0DB8:0::1', '8.8.8.8'), 'other IPv6 notation');
    Assert.AreEqual('2001:db8::2', lThrottle.ClientAddress('2001:db8::2', '8.8.8.8'), 'another address is not trusted');
    Assert.AreEqual('8.8.8.8', lThrottle.ClientAddress('10.0.0.5', '8.8.8.8:51234, 10.0.0.5:80'), 'ports are dropped');
    Assert.AreEqual(lThrottle.ClientKey('login', '10.0.0.5', '[2001:db8:1:2::5]:1000'),
      lThrottle.ClientKey('login', '10.0.0.5', '2001:db8:1:2::5'));
    Assert.AreEqual('2001:db8::7', lThrottle.ClientAddress('10.0.0.5', '2001:db8::7'),
      'no port in a bare IPv6 address');
    Assert.IsTrue(lThrottle.IsLocalClient('10.0.0.5', '192.168.1.20:5000'));
    Assert.IsFalse(lThrottle.IsLocalClient('10.0.0.5', '8.8.8.8:5000'));
  finally
    lThrottle.Free;
  end;
end;

procedure TAuthThrottleTests.FullTableLocksOutUntrackedKeys;
var
  lThrottle: TAuthThrottle;
  lRetry: Integer;
  i: Integer;
begin
  lThrottle := NewThrottle(Self, 2);
  try
    for i := 1 to 3 do
    begin
      lThrottle.RegisterFailure('a');
      lThrottle.RegisterFailure('b');
    end;
    Inc(FNowMs, 60000);
    lThrottle.RegisterFailure('c');
    lThrottle.RegisterFailure('d');
    Assert.IsFalse(lThrottle.IsBlocked('e', lRetry), 'below the maximum');
    lThrottle.RegisterFailure('e');
    Assert.IsTrue(lThrottle.IsBlocked('f', lRetry), 'every key outside the table');
    Assert.AreEqual(120, lRetry);
    Assert.IsTrue(lThrottle.IsBlocked('a', lRetry));
    Assert.AreEqual(60, lRetry, 'a tracked key keeps its own lockout');
    Inc(FNowMs, 120000);
    Assert.IsFalse(lThrottle.IsBlocked('f', lRetry), 'the lockout ends');
    lThrottle.Reset;
    Assert.IsFalse(lThrottle.IsBlocked('a', lRetry));
  finally
    lThrottle.Free;
  end;
end;

procedure TAuthThrottleTests.IPv6IsKeyedBySlash64;
begin
  Assert.AreEqual('2001:db8:1:2::/64', ClientAddressKey('2001:0db8:1:2:aaaa::1'));
  Assert.AreEqual(ClientAddressKey('2001:db8:1:2::5'), ClientAddressKey('[2001:db8:1:2:ffff:ffff:ffff:ffff]'));
  Assert.AreEqual('2001:db8:0:0::/64', ClientAddressKey('2001:db8::1'));
  Assert.AreEqual('1.2.3.4', ClientAddressKey('1.2.3.4'));
end;

procedure TAuthThrottleTests.MappedIPv4IsKeyedAsIPv4;
begin
  Assert.AreEqual('192.168.1.5', ClientAddressKey('::ffff:192.168.1.5'));
  Assert.AreEqual('192.168.1.5', ClientAddressKey('[::FFFF:c0a8:0105]'));
  Assert.AreEqual('fe80:0:0:0::/64', ClientAddressKey('fe80::1%eth0'));
  Assert.AreEqual('10.0.0.1', ClientAddressKey(' 10.0.0.1 '));
  Assert.AreEqual('garbage', ClientAddressKey('garbage'));
end;

procedure TAuthThrottleTests.FullTableNeverDropsBlockedKeys;
var
  lThrottle: TAuthThrottle;
  lRetry: Integer;
  i: Integer;
begin
  lThrottle := NewThrottle(Self, 10);
  try
    lThrottle.RegisterFailure('blocked');
    lThrottle.RegisterFailure('blocked');
    lThrottle.RegisterFailure('blocked');
    for i := 1 to 100 do
    begin
      lThrottle.RegisterFailure('flood' + IntToStr(i));
    end;
    Assert.IsTrue(lThrottle.IsBlocked('blocked', lRetry));
  finally
    lThrottle.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TCryptoTests);
  TDUnitX.RegisterTestFixture(TUrlTests);
  TDUnitX.RegisterTestFixture(TPinnedDllTests);
  TDUnitX.RegisterTestFixture(TAuthThrottleTests);

end.
