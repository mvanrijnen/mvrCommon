# Changelog

All changes to mvrCommon. Consumers pin the `stable` branch; a change marked **Breaking** needs a change in the
consuming project when it moves its submodule past it.

## Unreleased

- Initial set of shared units, extracted and generalised from DesktopIconKeeper, RDCManagerX, IPTVGateway and
  CoinTrader (see `docs/units.md`):
  - core: Lang, Log, LogRing, Time, Files, Version, UpdateCheck, Crypto, Backoff, AuthThrottle, Url, Worker,
    CallbackGuard
  - win: DllSearch, PinnedDll, Http, UpdateCheck, Autostart, SingleInstance, Shell, ConsoleHost, EventLog
  - ui: Theme
- Tools: NextVersion.ps1 + Version.targets (version.config.json), DcuOutput.props, i18n.py, Release.psm1,
  promote-stable.ps1, setup-consumer.ps1.
- Tools: sign-certumcloud.ps1, Authenticode signing of release files (from RDCManagerX's Tools\sign.ps1;
  thumbprint also per user in %APPDATA%\mvrCommon\signing.json).
- Templates: download stats workflow, `mvrcommon` Claude Code skill, CLAUDE.md section for consumers.
- setup-consumer.ps1: -SubPath for projects with their Delphi code in a subfolder; reads files as UTF-8 (#21).
- promote-stable.ps1: per-consumer submodule path, .\ for cmd files, Debug/test builds of consumers (#22).
- Build-up phase documented: stable is kept equal to main until the base is complete (#23).
- docs/connect-prompt.md (also in README): a Claude Code prompt that connects a project by itself (#24).
- Rule for what belongs in mvrCommon, in CLAUDE.md, conventions, the consumer section and the prompt (#25).
- tools/ClaudeSessions.ps1: opens one Claude Code session per project in Windows Terminal (#26).
- TAtomicFile.WriteBytes deletes its temp file when the write or the replace fails (#27).
- TUrl parses IPv4/IPv6 fully (`TryParseIPv6`, `TryMappedIPv4`, `IsIpLiteral`, `StripBrackets`): `IsPrivateAddress`
  now also knows fe80::/10, 0.0.0.0/8, `::`, expanded and hex IPv4-mapped forms, and refuses malformed IPv6;
  `ClientAddressKey` keys an IPv4-mapped address as its IPv4 (#28).
- mvr.Core.Lang: `TranslateComponent`/`TranslateComponentWith` translate the stored designer texts of a form (#29).
- mvr.UI.Theme: `IsActiveStyleDark` and `IsDarkColor` (#30).
- `TUpdateCheck.ParseRelease` reads only JSON string values (a number, array or object is no version and no
  longer raises); `TGitHubRepo.ReleaseTagUrl` (#31).
- tools/i18n.py for gettext-style projects: `--code` collects the constant `_()` arguments (a non-constant one is
  a problem), `--dfm` the stored DFM texts; multi-line texts, a `list` command, and an existing catalogue keeps its
  line endings (#32).
- Release.psm1: `ConvertTo-MsiVersion -DailyCounter` gives `yy.mm.(dd*1000+xxx)` for a daily build counter (#33).
- templates/vcl-app and tools/new-project.ps1: a new Delphi VCL app (Win64) on mvrCommon from its first build;
  `build.cmd` generates and builds it on every run (`notemplate` skips that) (#34).
- `TLogger.Clear` (empties the log and drops its backups under the lock) and `mvr.Win.StackTrace` (exception call
  stacks as module+offset, `ExceptionText` for a log line) (#35).
- `TPinnedDllSpec.Compression` (`TPinnedDllCompression.None`/`Gzip`): a gzip-compressed DLL resource is decompressed
  while it is extracted; first tests for `TPinnedDll`, with test resources that `build.cmd` compiles (#36).
- `NowUtc` reads the UTC clock (`GetSystemTime` on Windows, `clock_gettime` on POSIX) instead of converting
  local time, which was an hour off in the repeated autumn DST hour (#37).
- `ToIso8601Utc` formats with `TFormatSettings.Invariant`: a locale with '.' as time separator gave no valid
  ISO 8601 (#38).
- `UnixMsToUtc` builds the time from whole seconds and milliseconds (`IncMilliSecond(UnixToDateTime(...))`): the
  nearest TDateTime to the exact millisecond; the floating-point sum rounded twice and could miss it. `UtcToUnixMs` uses
  `DateTimeToMilliseconds` (#39).
- `mvr.Core.Config`: a general config reader that maps the properties of a class onto a YAML file through RTTI
  (strict: unknown keys, missing required keys and wrong values raise `EConfigError` with the path; exact decimals
  through `RegisterType`; nested objects, object lists, scalar arrays, a free subtree, also as JSON; writing with
  comments; JSON input and `ConvertJsonFile`). First vendored third-party code: VSoft.YAML
  (https://github.com/VSoftTechnologies/VSoft.YAML, Apache-2.0) in `3thParty\VSoft.YAML`; a project that uses the
  unit adds its search path and credits it (#40).
- `mvr.Core.Config`: an integer property needs an unquoted YAML integer; `"8470"` is text, as in JSON (#41).
- `mvr.Core.Config`: secrets from a secrets file. `${name}` in a string value is replaced by the secret from `secrets.txt` next to the config, or from the file named by the top-level key `secrets:`; `LoadDocument`, `ReadSecretsFile`. `ParseFile` and `ConvertJsonFile` leave placeholders alone (#42).
- Signed releases from the start: the project template gets `Tools/make-release.ps1` (signs the exe with
  `sign-certumcloud.ps1`, portable zip, version.json, SHA256SUMS, `-Publish`) and an MIT LICENSE; the signing rule
  is in the template CLAUDE.md, the consumer section and docs/conventions.md; a `signed-release` Claude Code skill
  (preconditions, SimplySign, build, verify every file, publish only on request), installed by setup-consumer.ps1,
  which now copies every skill in templates/claude/skills (#44).
- `TAuthThrottle.IsLocalClient`: every `X-Forwarded-For` hop must be private, not only the right-most one; an internet
  client behind two proxies counted as local (#45).
- `TLogger` keeps its backups when another program holds the log file open: the active file is renamed first (to
  `<name>.0.log`), the backups shift only when that worked (#46).
- promote-stable.ps1 stops on every failing git command and verifies the commit it builds and promotes;
  `tests\promote-stable.test.ps1` tests it from `build.cmd` (#47).
- `THttpsClient`: every error has a text with its code (WinHTTP errors were empty), so an answer that breaks off after
  status 200 is no longer ok; invalid UTF-8 is an error, not an exception (#48).
- Template: make-release.ps1 passes the signing options by name; a settings.json that is not UTF-8 no longer stops the
  app (#49).
- `TConsoleHost`: no empty lines and no two seconds extra while stopping (#50).
- `TAuthThrottle`: a trusted proxy is recognised in any notation (`::ffff:a.b.c.d`), and a port behind a forwarded hop
  is dropped (#51).
- `mvr.Core.Config`: a secret is shown as `***` in an error; `Single`, `Double` and `UInt64` are written with all digits
  they need; a file that is not UTF-8 raises `EConfigError` with its name (#52).
- `TLogger`: `OnLine` also gets a line that could not be written, `UseUtc` reads the UTC clock, a wrong format string is
  logged instead of raised; `TLogger` and `TAtomicFile` accept a file name without a folder (#53).
- `mvr.Core.Lang`: `_()` is safe in another thread during `SetUiLanguage` (#54).
- `TWorkerRunner.WaitStartDone`: a worker that is already done counts as started (#55).
- `TSingleInstance`: a first instance that runs as administrator is recognised (#56).
- `TBackoff`: its own random seed, and the jitter stays below the maximum (#57).
- `TUrl.Host` and `TUpdateCheck.IsAllowedDownloadUrl`: a query, fragment or backslash cannot fake the host (#58).
- `TCrypto.Pbkdf2Sha256` raises `ECryptoError` for fewer than 1 iteration; it silently used 1 (#63). A consumer that
  stores the number per user gets this error for a stored 0.
- `NextVersion.ps1`: accented letters and other Latin-1 characters stay intact in the version resource (#64).
- New unit `mvr.Win.FolderSecurity`: `TFolderSecurity.RestrictToAdmins` closes a data folder in ProgramData for normal
  users; a service calls it at its start (#59).
- `TAtomicFile` on POSIX: a saved file and its `.bak` keep the access rights; 0600 usually became 0644 (#59).
- `TAuthThrottle`: when the table is full of blocked keys, the other keys share one counter and can be locked out; they
  had unlimited attempts (#60).
- `TAtomicFile` writes to `<file>.part` instead of `<file>.tmp`; `RecoverInterruptedSave` never uses that possibly
  incomplete file and still takes over a `.tmp` of an older version (#61).
- `TLogRing.Since` gives all lines for a number from before a restart (#62).
- New unit `mvr.Core.Paths`: Windows and Unix paths by the rules of a given style, and `TPathMapper` for paths between
  systems (#65).
- New unit `mvr.Core.ConsoleHost`: `TConsoleHost` also runs on Linux (SIGTERM and SIGINT), with `InstallStopHandler`
  for the time before `Run`; `mvr.Win.ConsoleHost` stays as an alias (#66).
- New unit `mvr.Core.Web`: `TWebHelper` with MIME types, the bearer token of a header and a nesting limit for JSON (#67).
- New unit `mvr.Core.Http`: `TWebClient`, a GET for web APIs with a total time limit, a size limit, and redirects that do
  not take API keys to another host (#69).
- New unit `mvr.Core.Xml`: a small, safe XML reader without COM; `mvr.Core.Time` also reads RFC 822 dates (#70).
- `mvr.Core.Http`: `TWebClient.Post` (#71).
- `mvr.Core.Files`: `TFileMover`, moves and copies large files, also between volumes (#72).
- `mvr.Core.Http`: `TWebAnswer.Cookies` (#73).
- `mvr.Core.Files`: `TFileMover.TryLink`, a hard link instead of a copy (#74).
- `mvr.Core.Http`: `EWebError.Location`, where a refused redirect pointed to (#75).
- `mvr.Core.Http`: `TWebClient.Send`, any method such as PUT and DELETE (#76).
- `mvr.Core.Files`: `TFileLock`, a lock between processes on Windows and POSIX (#77).
- `mvr.Core.Connection`: a TCP connection with TLS from the system, for protocols other than HTTP (#78).
- `mvr.Core.Files`: `TAtomicFile` also works on a disk that keeps no access rights (#79).
- DUnitX tests (215) and `build.cmd` (Win64, Win32, Linux64 compile check).
