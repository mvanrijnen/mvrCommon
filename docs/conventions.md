# Conventions

The working rules the projects share. The coding standard itself (naming, layout, Dutch comments in the projects)
is in `W:\CLAUDE.md` on the build machine; this page covers the rules that are about how the projects are built,
released and maintained. A project's own `CLAUDE.md` may add to them.

## Repository and GitHub

- Everything on GitHub is English: README, docs, issues, commit messages, release notes.
- Every change gets an issue first and is closed from its commit with `Fixes #n`.
- Commits written by Claude are authored `Claude <noreply@anthropic.com>`, with the user as co-author.
- Third-party code is vendored under `3thParty\` (or a submodule there), with a `DEPENDENCIES.md`; mvrCommon itself
  is a submodule at `3thParty\mvrCommon` on branch `stable`.

## Shared code

- Code goes to mvrCommon when a second project needs it or the same code already exists in two projects, and
  always for a fix in code that is general by nature. App-specific code (names, schemas, settings, paths) and code
  tied to a third-party library a project vendors itself stay in the project. In doubt: keep it local and add a
  candidate line under "Not (yet) shared" in [units.md](units.md).

## Build

- Delphi 13 (RAD Studio 13.1, ProductVersion 37.0). Toolchain paths come from the central `D:\Data\build_d13.ini`
  (override the folder with `DELPHI_BUILD_CONFIG_PATH`); each project has a build cmd around it.
- DCU output outside the repository: `$(DCUFolder)\37.0\<Project>\<Platform>\<Config>` (`tools\DcuOutput.props`).
  Exe output: `.Output\<Platform>\<Config>` in the repository (git-ignored).
- A build produces no warnings or hints.

## Versions

- Desktop apps: `yyyy.mm.dd.xxx`, generated on every build (`tools\NextVersion.ps1`); `xxx` is a build counter
  kept per machine in the git-ignored `BuildNumber.json`, continuous (DesktopIconKeeper) or per day (RDCManagerX).
- Services and libraries with an API contract: `major.minor.patch[.build]` (IPTVGateway, CoinTrader).
- Tags are `v<version>`.

## Releases

- Desktop apps ship a portable zip, a setup.exe (Inno Setup 6) and an MSI (WiX 5; never 6+), with `SHA256SUMS.txt`.
  Never change an Inno `AppId` or an MSI `UpgradeCode` once released.
- Every release carries `version.json` (`{"tag_name","html_url"}`), downloaded first by the app's update check.
  GitHub counts the downloads, which makes it the update-check counter; `.github\workflows\stats.yml` records the
  totals daily on the orphan branch `stats` (`downloads.csv`).
- When test-running a build, switch the update check off in its settings, or the check counts as a real user.
- Release notes list the resolved issues (`Get-ResolvedIssuesMarkdown` in `tools\Release.psm1`).
- Every published Windows binary is signed (Authenticode, SHA-256, RFC 3161 timestamp) with `tools\sign-certumcloud.ps1`:
  the exe before it is packed, the setup.exe and its uninstaller through Inno Setup's `SignTool`
  (`SignedUninstaller=yes`), the MSI after `wix build`. The SHA-256 sums are of the signed files and the notes say
  the files are signed. One certificate (Certum open source, SimplySign) serves every project; its thumbprint lives
  outside git (`MVR_SIGN_THUMBPRINT` or `%APPDATA%\mvrCommon\signing.json`). Without it nothing is signed and the
  release still builds. Never publish the bare exe.

## Runtime

- Times are UTC in storage and on the wire (`mvr.Core.Time`); local time only at the UI edge.
- Settings and data files are written atomically (`TAtomicFile`); a crash never leaves half a file.
- Per-user data in `%APPDATA%\<App>` (roaming) or `%LOCALAPPDATA%\<App>` (caches, logs); services in
  `%ProgramData%\<App>` (`TAppPaths`).
- UI: Dutch source texts as resourcestrings, English via `lang\en.po` and `_()` (`mvr.Core.Lang`); light/dark/system
  theme via VCL styles (`mvr.UI.Theme`).
- Desktop apps put `mvr.Win.DllSearch` first in the dpr, load their own DLLs only hash-pinned (`mvr.Win.PinnedDll`)
  and warn when started from the Downloads folder.
- Services follow "one core + thin hosts": a `TWorkerRunner` owns the app; the Windows service, console daemon and
  VCL dev host only start and stop it (`mvr.Core.ConsoleHost` for the console).
- Background work never touches the UI directly: `TThread.Queue` guarded by an `ICallbackGuard`.
- A URL from outside is only opened when it is a safe https URL (`TShellHelper.OpenHttpsUrl`).
