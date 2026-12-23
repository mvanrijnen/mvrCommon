# Tools

All tools run from a project folder with mvrCommon at `3thParty\mvrCommon`, unless noted.

## NextVersion.ps1 + Version.targets

Writes `<Name>.VersionInfo.rc` (VERSIONINFO) and increments the build counter in `BuildNumber.json`.

```
powershell -NoProfile -ExecutionPolicy Bypass -File 3thParty\mvrCommon\tools\NextVersion.ps1 -ProjectDir .
```

Settings in the project's `version.config.json` (see `templates\version.config.json` and the script header):
`name`, `description`, `company`, `copyright`, `scheme` (`date` = yyyy.mm.dd.xxx, `plain` = major.minor.patch.xxx
with `baseVersion`), `counter` (`continuous` or `daily`), `fileType` (`app`/`dll`), `rcFile`, `language`.
The texts may hold Latin-1 characters (accented letters, the copyright sign); `brcc32` cannot read others.
`-NoIncrement` regenerates the .rc without counting a build. `Version.targets` runs it in IDE and MSBuild builds
before the resource compiler (not in the IDE's background compile).

## DcuOutput.props

Sets `DCC_DcuOutput` to `$(DCUFolder)\$(ProductVersion)\$(ProjectName)\$(Platform)\$(Config)`, reading DCUFolder
from the IDE registry on command-line builds. Import before `CodeGear.Delphi.Targets`.

## i18n.py

```
python 3thParty\mvrCommon\tools\i18n.py update   [--root DIR] [--src DIR ...] [--po FILE] [--name NAME] [--resource NAME] [--code] [--dfm]
python 3thParty\mvrCommon\tools\i18n.py check    (same options)
python 3thParty\mvrCommon\tools\i18n.py list     (same options)
```

Keeps `lang\en.po` in step with the Dutch source texts. Resourcestrings are always collected; each must be a
single literal. Gettext-style projects, where the Dutch text is the argument of `_()` and forms are translated
with `TranslateComponent`, add `--code` (the constant argument of every `_()` call: literals, `#nn` and `+`; any
other argument except a bare resourcestring name is a problem) and `--dfm` (Caption, Hint, TextHint, Title,
Filter, Items.Strings and Text in collection items of the `.dfm` files). `check` exits 1 when a text has no
translation or on a problem; `list` prints the untranslated texts. An existing catalogue keeps its line endings.

## Release.psm1

PowerShell module for make-release scripts: `Get-ExeVersion`, `ConvertTo-MsiVersion`, `New-VersionJson`,
`Write-Sha256Sums`, `Get-ResolvedIssuesMarkdown` (needs `gh`), `Find-Tool`, `ConvertTo-LicenseRtf`.
`ConvertTo-MsiVersion` gives `yy.mm.xxx`; a project with `"counter": "daily"` passes `-DailyCounter` for
`yy.mm.(dd*1000+xxx)`, otherwise its MSI version would drop when the counter restarts.

## sign-certumcloud.ps1

Authenticode signing for release scripts and Inno Setup (`SignTool`): `-IsConfigured` prints yes/no; otherwise it
signs each file with SHA-256 and an RFC 3161 timestamp and verifies it (`-Description` product name, optional `-Url`).
Made for Certum's open-source cloud certificate (SimplySign Desktop logged in puts it in the certificate store);
any certificate in the store works by thumbprint. The thumbprint comes from `MVR_SIGN_THUMBPRINT`, a project's own
git-ignored `-ConfigFile`, or per user `%APPDATA%\mvrCommon\signing.json` (`{"thumbprint": "...", "timestampUrl": "..."}`),
never from git. Without one nothing is signed and the build still works.

## setup-consumer.ps1

Connects a project to mvrCommon (submodule on `stable`, the `mvrcommon` and `signed-release` skills, CLAUDE.md section); safe to re-run.
See [consuming.md](consuming.md).

## new-project.ps1

```
powershell -File tools\new-project.ps1 -Name MyTool -ProjectDir C:\Projects\MyTool [-CommonPath <mvrCommon folder>]
```

Creates a new Delphi VCL app (Win64) from `templates\vcl-app`: copies it, replaces the placeholder `MyApp` in file
names and contents (byte order marks and line endings kept), gives each `.dproj` a new `ProjectGuid`, runs
`git init -b main` and `setup-consumer.ps1`. Commits nothing, pushes nothing, creates no GitHub repository.
`-CommonPath` links `3thParty\mvrCommon` to a local checkout (junction) instead of adding the submodule; `build.cmd`
uses that for its template check. See [consuming.md](consuming.md#starting-a-new-project).

## ClaudeSessions.ps1

Opens one Claude Code session per project in Windows Terminal tabs (after `claude update`): every tab starts in
its project folder with the project name as title. Copy it outside the repositories, list your projects in the
SESSIONS block (name, folder, optional profile, tab colour and command) and run it.

## promote-stable.ps1 (in mvrCommon)

```
powershell -File tools\promote-stable.ps1 [-SkipConsumers] [-DryRun]
```

Run in the mvrCommon checkout on `main`. Checks a clean tree in sync with `origin/main`, runs `build.cmd` and the
i18n check, builds every consumer in `tools\consumers.json` that has a checkout and an mvrCommon submodule against
this `main` commit (the submodule is restored afterwards), then fast-forwards `stable` on GitHub. It stops at any
failing git command, for example a consumer submodule with local changes that refuses the checkout. Consumer builds
are real builds: they increase the consumers' local build counters.

## build.cmd (in mvrCommon)

Builds and runs the DUnitX tests for Win64 and Win32, tests `promote-stable.ps1` against scratch repositories
(`tests\promote-stable.test.ps1`), compiles every `src\core` unit for Linux64, and checks the
project template: `new-project.ps1` generates it into `%TEMP%\mvrCommon-template\TplCheck` (linked to this working
copy), its `build.cmd` builds app and tests without warnings or hints and runs the tests, and its i18n check must
pass. Fails on any error, warning or hint in mvrCommon code. `build.cmd nolinux` and `build.cmd notemplate` skip
a step.
