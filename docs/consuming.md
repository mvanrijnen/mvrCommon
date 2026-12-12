# Using mvrCommon in a project

With Claude Code, paste the prompt from [connect-prompt.md](connect-prompt.md) into a session in the project's
folder: it performs the steps below by itself.

## 1. Add the submodule

```
cd W:\MyProject
powershell -File <path to an mvrCommon checkout>\tools\setup-consumer.ps1 -ProjectDir .
```

This runs `git submodule add -b stable https://github.com/mvanrijnen/mvrCommon.git 3thParty/mvrCommon`, copies the
`mvrcommon` Claude Code skill to `.claude\skills\mvrcommon` and adds the mvrCommon section to the project's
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
