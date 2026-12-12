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

## setup-consumer.ps1

Connects a project to mvrCommon (submodule on `stable`, `mvrcommon` skill, CLAUDE.md section); safe to re-run.
See [consuming.md](consuming.md).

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
this `main` commit (the submodule is restored afterwards), then fast-forwards `stable` on GitHub. Consumer builds
are real builds: they increase the consumers' local build counters.

## build.cmd (in mvrCommon)

Builds and runs the DUnitX tests for Win64 and Win32 and compiles every `src\core` unit for Linux64. Fails on any
error, warning or hint in mvrCommon code.
