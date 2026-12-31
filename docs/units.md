# Units

Every unit has a header comment with its rules and `///` docs on each public declaration; this page is the map.
"Replaces" names the project code the unit was extracted from.

## src/core: cross-platform (Win32, Win64, Linux64)

| Unit | Main types and routines | Replaces |
|---|---|---|
| `mvr.Core.Lang` | `TUiLanguage` (System/Dutch/English), `_()`, `SetUiLanguage`, `ResolveLanguageCode`, `SystemLanguageCode`, `UiLanguageFromName`, `ParsePoCatalogue`, `TranslateComponent`/`TranslateComponentWith` (stored designer texts of a form, RTTI only) | `IconKeeper.Core.Lang`, `RdcmX.Lang` |
| `mvr.Core.Log` | `TLogger` (levels, Format overloads, `Exception`, rotation `MaxSizeBytes`/`BackupCount`, `Clear`, `UseUtc`, `OnLine` hook), `TLogLevel` | `IconKeeper.Core.Log`, `TRdcLog`, `CoinTrader.Core.Log` (file part) |
| `mvr.Core.LogRing` | `TLogRing` (last N lines in memory, `Since(seq, minLevel, max)` for polling log views), `TLogRingLine` | `TLogRing` (IPTVGateway), the recent-lines buffer of `CoinTrader.Core.Log` |
| `mvr.Core.Time` | `NowUtc`, `TClockFunc`/`SystemClock`, `ToIso8601Utc`, `TryIso8601ToUtc`, `TryRfc822ToUtc`, `UnixMsToUtc`, `UtcToUnixMs`, `UtcToLocal`, `MonotonicMs` | `CoinTrader.Core.Time`, IPTV `DateTimeToIsoUtc`/`NowUtc`, Bitvavo Unix-ms helpers |
| `mvr.Core.Files` | `TAtomicFile` (`WriteText`/`WriteBytes` with optional `.bak`, `ReadText`, `TryReadText`, `RecoverInterruptedSave`, `ReplaceFile`), `TFileMover` (`Move`/`Copy` of large files, also between volumes, with progress; `TryLink`), `TFileLock` (`TryTake`: a lock between processes), `TAppPaths` (`ExeDir`, `RoamingDataDir`, `LocalDataDir`, `CommonDataDir` with env override, `SeedFile`) | `TAppFiles` (DesktopIconKeeper), atomic saves in RDCManagerX (4x), IPTV `ReplaceFileAtomic`/`RecoverInterruptedSave`, CoinTrader `DefaultDataDir` |
| `mvr.Core.Version` | `TAppVersion` (`IsVersion` 1-4 parts, `Compare`, `IsNewer`, `FromTag`, `GetFileVersion` on Windows in date or plain format) | `RdcCompareVersions`, `TUpdateCheck.CompareVersions`, IPTV `CompareAppVersions`, `AppVersionNumber` |
| `mvr.Core.UpdateCheck` | `TGitHubRepo` (owner/name, `ReleasesUrl`, `VersionAssetPath`, `ApiLatestPath`, `ReleaseTagUrl`), `TReleaseInfo`, `TUpdateCheck` (`ParseRelease` for the API shape and `{"version"}`, `IsAllowedDownloadUrl`, `IsDue`, `BuildVersionJson`) | the parsing half of `RdcmX.UpdateCheck`, `IconKeeper.Core.UpdateCheck`, `IPTV.App.UpdateCheck` |
| `mvr.Core.Crypto` | `TCrypto` (`SecureRandomBytes`/`Hex` via BCryptGenRandom or /dev/urandom, `Pbkdf2Sha256`, `Sha256Hex`, `ToHex`, constant-time `IsSameBytes`/`IsSameText`, `WipeBytes`, `WipeString`), `ECryptoError` | CoinTrader `Pbkdf2Sha256`/`SecureRandomBytes`, IPTV `SecureRandomBytes`/`IsSamePassword`, RDCManagerX `RandomBytes`/`WipeBytes` |
| `mvr.Core.Backoff` | `TBackoff` record (doubling delay with cap and jitter, `NextDelayMs(RetryAfter)`, `Reset`, `Attempts`) | CoinTrader `NextBackoff`, IPTV 429/503 backoff |
| `mvr.Core.AuthThrottle` | `TAuthThrottle` (failed-login lockout per key with monotonic clock, capped table, `ClientAddress` with trusted X-Forwarded-For, `IsLocalClient`, `ClientKey`), `ClientAddressKey` (IPv6 /64), `JoinForwardedFor` | `IPTV.Api.AuthThrottle`, the lockout in `CoinTrader.App.Auth` |
| `mvr.Core.Url` | `TUrl` (`Host`, `HasUnsafeChars`, `IsSafeHttpsUrl`, `IsHostOrSubdomain`, `IsLoopbackIPv4`, `IsPrivateAddress`, `IsIpLiteral`, `TryParseIPv4`, `TryParseIPv6`, `TryMappedIPv4`, `StripBrackets`) | `RdcmX.NetSafety`, IPTV `IsPrivateAddress`/`IsIpLiteral` |
| `mvr.Core.Worker` | `TWorkerRunner` (abstract `Startup`/`Shutdown`, optional `Run`; `WaitForStop`, `StopRequested`, `SignalStop`, `StopAndWait`, `WaitStartDone`, `State`, `LastError`, `OnStateChanged`), `TWorkerState` | `TAppRunner` in CoinTrader and IPTVGateway |
| `mvr.Core.Xml` | `TXml.Parse` into a tree of `TXmlNode` (`Find`, `ChildText`, `Attribute`, `LocalName`); refuses a DOCTYPE, limited depth, same on Windows and Linux without COM | new, for AllArr |
| `mvr.Core.Config` | `TConfig` (`LoadFromFile`/`LoadFromString`/`Load(node)`, `SaveToFile`/`SaveToString`/`ToDocument`, `RegisterType` for exact or project types, `ParseFile`/`ParseText`, `LoadDocument`/`ReadSecretsFile` for secrets, `ToJson`, `ConvertJsonFile`), attributes `ConfigKey`, `ConfigRequired`, `ConfigIgnore`, `ConfigComment`, `ConfigAllowUnknown`, `EConfigError` (with `Path`). Maps the properties of a class onto a YAML file through RTTI; strict; secrets stay out of the config: `${name}` comes from `secrets.txt` next to it (`name: value` lines) or from the file named by a top-level `secrets:` key; built on [VSoft.YAML](https://github.com/VSoftTechnologies/VSoft.YAML) (Apache-2.0, vendored in `3thParty\VSoft.YAML`; extra search path, see `3thParty\DEPENDENCIES.md`) | the hand-written JSON config reader of `CoinTrader.App.Config` |
| `mvr.Core.CallbackGuard` | `ICallbackGuard` (`IsValid`, `Invalidate`), `NewCallbackGuard` | `IRdcCallbackGuard` (RDCManagerX), `TCallbackGuard` (DesktopIconKeeper) |
| `mvr.Core.Paths` | `TOsPath` (`DetectStyle`, `Normalize`, `Combine`, `FileName`, `Folder`, `IsSame`, `IsInside`, all by the rules of a given `TPathStyle` Windows/Unix instead of the running system), `TPathMapper` (`Add`, `TryMap`, `TryMapBack`: paths between systems by prefix), `EPathError` | new (AllArr) |
| `mvr.Core.Web` | `TWebHelper` (`MimeType` of a file name, `BearerToken` of an Authorization header, `IsJsonTooDeep` against stack overflow in the JSON parser) | IPTV `MimeType`/`BearerToken`/`JsonNestingExceeds`, CoinTrader `MimeType` |
| `mvr.Core.Connection` | `TNetConnection` (`Read`, `Write`, `Abort` from another thread): TCP over IPv4 and IPv6 with time limits, and TLS from the system (SChannel, OpenSSL 3) with the certificate checked; `EConnectionError.Failure` says why it failed | new, for NNTP in AllArr |
| `mvr.Core.Http` | `TWebClient` (`Get`, `Post` and `Send` with a total time limit, size limit, added headers that stay with their host after a redirect; `Encode`, `AddQuery`), `TWebAnswer` (`IsOk`, `Text`, `RetryAfterSec`, `Cookies`), `EWebError` | the THTTPClient wrappers of CoinTrader and PostcodeX, the https part of `IPTV.Source.Http` |
| `mvr.Core.ConsoleHost` | `TConsoleHost.Run(Worker, Banner)` (Windows: Ctrl+C/close/logoff/shutdown, QuickEdit off; Linux: SIGTERM/SIGINT; queued console writer, exit code), `InstallStopHandler`, `WriteLine`, `DisableQuickEdit`, `IsStopRequested` | `CoinTraderConsole.dpr`, the IPTV console daemon |

## src/win: Windows only

| Unit | Main types and routines | Replaces |
|---|---|---|
| `mvr.Win.DllSearch` | Initialization restricts the DLL search path to System32; `IsDllSearchRestricted`. Must be the first unit in the dpr. | `RdcmX.DllSearch` |
| `mvr.Win.PinnedDll` | `TPinnedDll.Load(TPinnedDllSpec, out Path, out Error)`, `FileSha256`; `TPinnedDllSpec` (resource, base name, SHA-256, install and extract folder, app name, `Compression` None/Gzip) | `RdcmX.PinnedDll` |
| `mvr.Win.Http` | `THttpsClient` (WinHTTP, https only, redirect allow-list, size cap, system proxy), `THttpResult`, `TAllowUrlFunc` | WinHTTP code in the update checks of DesktopIconKeeper and RDCManagerX |
| `mvr.Win.UpdateCheck` | `TWinUpdateCheck.FetchLatestRelease(Repo, UserAgent, out Release, out Error)`: version.json first, API fallback | `TUpdateCheck.FetchLatestRelease`, `RdcFetchLatestRelease` |
| `mvr.Win.Autostart` | `TAutostart` (`IsEnabled`, `SetEnabled`, `BuildCommand`; per value name, with arguments) | `IconKeeper.Core.Autostart` |
| `mvr.Win.FolderSecurity` | `TFolderSecurity.RestrictToAdmins(Folder)`: only SYSTEM and Administrators can open a data folder with secrets; a folder with rights of its own is left alone | `RestrictDataFolder` (IPTVGateway) |
| `mvr.Win.SingleInstance` | `TSingleInstance` (`IsFirst`, `SignalFirst`, `ActivateMessage`) | ad-hoc mutexes |
| `mvr.Win.StackTrace` | `TStackTrace` (`Install`: exceptions carry their call stack in `E.StackTrace`; `AddressText` = module+$offset for the .map; `ExceptionText(Context, E)` for a log line) | `TRdcLog` (RDCManagerX) |
| `mvr.Win.Shell` | `TShellHelper` (`OpenHttpsUrl` with safety check, `OpenFile`, `ShowInExplorer`, `DownloadsFolder`, `IsRunningFromDownloads`) | `RdcOpenAuthUrl`, `WarnIfStartedFromDownloads`, ShellExecute calls |
| `mvr.Win.ConsoleHost` | The old name of `mvr.Core.ConsoleHost`; new code uses that one. | |
| `mvr.Win.EventLog` | `TEventLogWriter` (`Write(Level, Text)` to the Application log) | `TService.LogMessage` use in IPTVGateway |

## src/ui: VCL

| Unit | Main types and routines | Replaces |
|---|---|---|
| `mvr.UI.Theme` | `TUiTheme` (System/Light/Dark), `ApplyTheme`, `IsDarkTheme`, `SystemUsesDarkTheme`, `UiThemeFromName`, `IsActiveStyleDark`, `IsDarkColor` | `RdcmX.UI.Theme`, `IconKeeper.UI.Theme` |

## Not (yet) shared, on purpose

- MARS/Indy/TaurusTLS server and HTTP code (IPTVGateway, CoinTrader): tied to third-party libraries that are
  vendored per project. A shared unit would force one library version on every project.
- Storage (SQLite state stores, the credential vault of RDCManagerX): app-specific schemas.
- AES-GCM via CNG (`TRdcCrypto` in RDCManagerX): a candidate for `mvr.Win.Crypto` once a second project needs it.
- IPTVGateway's daily scheduler: candidate for `mvr.Core.Schedule` once a second project needs it.
