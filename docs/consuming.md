# Using mvrCommon in a project

With Claude Code, paste the prompt from [connect-prompt.md](connect-prompt.md) into a session in the project's
folder: it performs the steps below by itself. A new project starts from the template instead (next section).

## Starting a new project

```
powershell -File <path to an mvrCommon checkout>\tools\new-project.ps1 -Name MyTool -ProjectDir C:\Projects\MyTool
```

`-ProjectDir` must not exist or be empty. The script copies `templates\vcl-app`, replaces the placeholder `MyApp`
(case-sensitive, in file names and contents; `-Name` must be a Delphi identifier), gives each `.dproj` a new
`ProjectGuid`, runs `git init -b main` and `setup-consumer.ps1`. It commits nothing, pushes nothing and creates no
GitHub repository. Then: `build.cmd`, describe the app in `CLAUDE.md`, `README.md` and `version.config.json`, and
make the first commit.

What the new project has (RDCManagerX is the reference for these choices):

| File | Contents |
|---|---|
| `<Name>.dpr` | `mvr.Win.DllSearch` first; mvrCommon units through the search path (never `in '...'`); `ApplyStartupSettings` applies theme (`mvr.UI.Theme`) and language (`mvr.Core.Lang`) before `CreateForm`; `{$R}` for `Source\Version.rc`, `Source\Lang.rc` and `Source\Styles.rc` |
| `<Name>.dproj` | Win64 Debug/Release; search path `Source` + mvrCommon `src\core;src\win;src\ui`; `DcuOutput.props` imported before and `Version.targets` after `CodeGear.Delphi.Targets`; `VerInfo_IncludeVerInfo` false; no `Custom_Styles`; `RcCompile` for the three .rc files; a PostBuildEvent that calls `Tools\afterbuild.cmd` when it exists |
| `Source\<Name>.UI.Main.pas/.dfm` | Main form: `TranslateComponent(Self)` in `DoCreate`, one `_()` text in code, one DFM text |
| `Source\<Name>.Core.Settings.pas` | `settings.json` in `%APPDATA%\<Name>` (theme, language) via `TAppPaths`/`TAtomicFile`, without VCL |
| `Source\Lang.rc`, `Source\Lang\en.po`, `Source\Styles.rc` | `LANG_EN` + `MVR_LANG_EN`; Windows11ModernLight/Dark from the submodule |
| `Tests\<Name>Tests.dpr/.dproj` | DUnitX console with one test; search path without `src\ui`, so no VCL in the test exe |
| `build.cmd` | MSBuild of app and tests (Win64), runs the tests, fails on any compiler warning or hint |
| `Tools\i18n.cmd`, `Tools\afterbuild.cmd` | `i18n.py --code --dfm`; an empty after-build hook |
| `Tools\make-release.ps1`, `LICENSE` | Release build, the exe signed with `sign-certumcloud.ps1` when a certificate is configured, portable zip (exe + LICENSE), `version.json`, `SHA256SUMS.txt`; `-Publish` makes the GitHub release. MIT license with the current year |
| `version.config.json` | Scheme `date` (`yyyy.mm.dd.xxx`), counter `continuous`: the build number never resets. Set `"counter": "daily"` for a number that restarts every day (RDCManagerX does that; its MSI version then needs `ConvertTo-MsiVersion -DailyCounter`) |
| `.gitignore`, `.gitattributes` | Build output, `BuildNumber.json`, the generated `Source\Version.rc`, `__pycache__`; CRLF in the working tree |
| `CLAUDE.md` | House rules (build and test, no warnings or hints, UTF-8 with BOM and CRLF, English in code and on GitHub, coding style) plus the mvrCommon section from `setup-consumer.ps1` |

mvrCommon's `build.cmd` generates the template into `%TEMP%\mvrCommon-template\TplCheck` on every run and builds
it, so the template keeps building against the current units.

## 1. Add the submodule

```
cd W:\MyProject
powershell -File <path to an mvrCommon checkout>\tools\setup-consumer.ps1 -ProjectDir .
```

This runs `git submodule add -b stable https://github.com/mvanrijnen/mvrCommon.git 3thParty/mvrCommon`, copies the
`mvrcommon` and `signed-release` Claude Code skills to `.claude\skills` and adds the mvrCommon section to the project's
`CLAUDE.md`. Nothing is committed: review and commit it under the project's own rules.

Why a submodule on `stable`: the project records the exact mvrCommon commit it was built and tested with, an update
is one deliberate commit in the project, and `stable` only contains commits that every project on the build
machine compiled against (see `tools\promote-stable.ps1`).

A fresh clone of the project needs `git clone --recurse-submodules`, or `git submodule update --init` afterwards.

## 2. Unit search path

Add the folders the project needs, relative to the project folder:

| Project type | Search path |
|---|---|
| Windows VCL app | `3thParty\mvrCommon\src\core;3thParty\mvrCommon\src\win;3thParty\mvrCommon\src\ui` |
| Windows service / console | `3thParty\mvrCommon\src\core;3thParty\mvrCommon\src\win` |
| Cross-platform core (Linux64) | `3thParty\mvrCommon\src\core` |

A project that uses `mvr.Core.Config` (YAML configs) also adds `3thParty\mvrCommon\3thParty\VSoft.YAML\Source` (and
the same folder to `-I` in a dcc build cmd). It then names VSoft.YAML
(https://github.com/VSoftTechnologies/VSoft.YAML, Apache-2.0) in its own `3thParty\DEPENDENCIES.md` and README; see
mvrCommon's `3thParty\DEPENDENCIES.md`.

In the `.dproj`: `DCC_UnitSearchPath` of the base configuration. In a `dcc` build cmd: add them to `-U`. Do not add
the files to the `.dpr` with `in '...'`: the search path keeps the project file independent of the folder layout.

## 3. Resources

When the project uses `mvr.Core.Lang` (English UI), embed the mvrCommon catalogue next to the project's own in the
project's `.rc`:

```
LANG_EN      RCDATA "lang\\en.po"
MVR_LANG_EN  RCDATA "3thParty\\mvrCommon\\lang\\en.po"
```

When the project uses `mvr.UI.Theme`:

```
WINDOWS11MODERNLIGHT VCLSTYLE "3thParty\\mvrCommon\\styles\\Windows11ModernLight.vsf"
WINDOWS11MODERNDARK  VCLSTYLE "3thParty\\mvrCommon\\styles\\Windows11ModernDark.vsf"
```

## 4. Build tools (optional, per project)

| Tool | How to use it |
|---|---|
| Version number | Put a `version.config.json` in the project folder (`templates\version.config.json`), import `3thParty\mvrCommon\tools\Version.targets` in the `.dproj` after `CodeGear.Delphi.Targets`, include the generated `<Name>.VersionInfo.rc` from the project's `.rc`, and git-ignore `BuildNumber.json` and the generated `.rc`. A dcc build cmd calls `NextVersion.ps1 -ProjectDir .` itself. |
| DCU folder | Import `3thParty\mvrCommon\tools\DcuOutput.props` in the `.dproj` before `CodeGear.Delphi.Targets`. |
| Translations | `python 3thParty\mvrCommon\tools\i18n.py update` / `check` in the project folder (options: `--src`, `--po`, `--name`; `--code --dfm` for a gettext-style project). |
| Releases | `Import-Module 3thParty\mvrCommon\tools\Release.psm1` in the project's make-release script: `Get-ExeVersion`, `ConvertTo-MsiVersion`, `New-VersionJson`, `Write-Sha256Sums`, `Get-ResolvedIssuesMarkdown`, `Find-Tool`, `ConvertTo-LicenseRtf`. |
| Download stats | Copy `templates\github\workflows\stats.yml` to `.github\workflows\`. |

## 5. Moving to a newer mvrCommon

```
git submodule update --remote 3thParty/mvrCommon
```

Read `3thParty\mvrCommon\CHANGELOG.md` for **Breaking** entries, build and test the project, and commit the new
pointer in its own commit. The `/mvrcommon update` skill does exactly this.

## 6. Changing mvrCommon

Never edit a shared unit only inside a project. Make the change in mvrCommon (`3thParty\mvrCommon` is a full
checkout: `git checkout main` there), with an issue, tests and a CHANGELOG line, run `build.cmd`, push `main`, then
promote with `tools\promote-stable.ps1` and update the submodule pointer in the project. The project may build
against `main` while you work, but only ever commits a pointer that is on `stable`.

## Migrating existing project code

Replace a project unit with its mvrCommon counterpart in its own commit and issue, one topic at a time; the
"Replaces" column of [units.md](units.md) says which unit replaces what. Most are drop-in with a rename; the
differences that need attention:

- `TLogger` is an instance (the projects had class-level loggers): keep one global instance in the project, e.g.
  `GLog := TLogger.Create(TPath.Combine(TAppPaths.LocalDataDir('MyApp'), 'MyApp.log'))`.
- Update checks: `TGitHubRepo.Create('mvanrijnen', 'MyApp')` replaces the hard-coded URLs, and the result type is
  `TReleaseInfo`.
- `TAutostart` takes the Run value name as a parameter.
- `TPinnedDll.Load` takes a `TPinnedDllSpec` record with the app name for the extract folder.
- Settings names (`cUiLanguageNames`, `cUiThemeNames`) are unchanged, so existing settings files keep working.
