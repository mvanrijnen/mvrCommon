# CLAUDE.md

MyApp: a Delphi 13 VCL app (Win64). Describe here in a few lines what it does and for whom.

The house rules in `W:\CLAUDE.md` apply in full (toolchain, output paths, repo hygiene, code style). This file only
adds to them.

## Build and test

- `build.cmd [Debug|Release]` (default Debug) builds `MyApp.dproj` and `Tests\MyAppTests.dproj` (Win64) with
  MSBuild and runs the tests. It fails on any compiler warning or hint: **the build must produce no warnings or
  hints**. Build and test after every change, before every commit.
- Toolchain from the central `build_d13.ini` (`DELPHI_ROOT`). The DCU folder comes from mvrCommon's
  `tools\DcuOutput.props` (imported before `CodeGear.Delphi.Targets`).
- Tests are DUnitX (console). Run one test with `--run:MyApp.Tests.Settings.TSettingsTests`. The test project's
  search path has mvrCommon `src\core` and `src\win` but not `src\ui`: keep VCL out of the tested units.
- After every build the PostBuildEvent calls `Tools\afterbuild.cmd <Config> <exe path>` when it exists. In the
  repository that file is empty and stays empty; fill it locally and mark it with
  `git update-index --skip-worktree Tools/afterbuild.cmd`.
- Version `yyyy.mm.dd.xxx`, xxx a continuous build number that never resets: mvrCommon's `tools\Version.targets`
  runs `NextVersion.ps1` before the resource compile. It reads `version.config.json`, counts in the git-ignored
  `BuildNumber.json` and writes the git-ignored `Source\Version.rc`. `VerInfo_IncludeVerInfo` stays false (one
  version resource). For a build number per day set `"counter": "daily"`.

## Release

- `Tools\make-release.ps1 [-NoBuild] [-Publish]` builds Release (with the tests), signs the exe when a certificate is
  configured, and makes the portable zip (exe + LICENSE), `version.json` and `SHA256SUMS.txt` in
  `Win64\Release\dist`. `-Publish` creates the GitHub release (tag `v<version>`) with the resolved issues in the
  notes; commit and push first. Never publish the bare exe.
- Signing: mvrCommon's `tools\sign-certumcloud.ps1` (see the mvrCommon section below); for the Certum cloud
  certificate SimplySign Desktop must be running and logged in. A setup.exe (Inno Setup 6) or MSI (WiX 5, not 6+)
  added later is signed the same way (Inno `SignTool` with `SignedUninstaller=yes`, the MSI after `wix build`).

## Language, GitHub and documentation

- Everything on GitHub is **English**: README, docs, issues, commit messages, release notes. Code comments in
  English too.
- Every change gets a GitHub issue, closed from the commit (`Fixes #n`). Commits written by Claude are authored
  `Claude <noreply@anthropic.com>` with the user as co-author.
- The app UI is Dutch (source) + English, gettext style (`mvr.Core.Lang`): every user-visible literal in code goes
  through `_('Dutch text')`, format strings too (`Format(_('Versie %s'), [...])`); the argument must be a constant.
  Forms translate their DFM texts in `DoCreate` (`TranslateComponent(Self)`). English lives in
  `Source\Lang\en.po` (RCDATA `LANG_EN`, `Source\Lang.rc`), next to mvrCommon's own `MVR_LANG_EN`. After changing
  texts: `Tools\i18n.cmd update`, translate the new entries, and `Tools\i18n.cmd check` must pass.
- Theme (system/light/dark) and language (system/en/nl) come from `settings.json` (`MyApp.Core.Settings`,
  `%APPDATA%\MyApp`) and are applied once in the dpr (`ApplyStartupSettings`) before the first form. The VCL styles
  come from `Source\Styles.rc`, so the IDE's Project Options > Appearance page stays empty.

## Files

- Delphi sources (`.pas`, `.dpr`, `.dproj`) are UTF-8 **with BOM** and CRLF; other text files UTF-8 without BOM
  and CRLF (`.gitattributes`). Never write a `.cmd` with a BOM.
- Units live in `Source\`, named `MyApp.<Area>.<Name>` (for example `MyApp.Core.*`, `MyApp.UI.*`); add each one to
  the dpr with `in 'Source\...'`. mvrCommon units come through the search path, never with `in '...'`.
- `mvr.Win.DllSearch` stays the first unit in the dpr.

## Coding style (mandatory)

- Uses clauses grouped in this order: `Winapi.*`, `System.*`, `Xml.*`, `Data.*`, `FireDAC.*`, `Vcl.*`, `FMX.*`,
  third-party, own shared libraries (`mvr.*`), project units. Sort each group alphabetically (case-insensitive).
- Always use full namespaced unit names.
- Do not wrap lines at 80 chars; long lines are fine.
- Prefix locals with `l`, fields with `F` and parameters with `A`.
- Keep event handlers thin: they only call a named procedure or function.
- `try`/`finally` for every object you create; no leaks (`ReportMemoryLeaksOnShutdown` is on in Debug).
- Never log passwords or other secrets.
