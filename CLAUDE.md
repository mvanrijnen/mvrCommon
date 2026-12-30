# CLAUDE.md

mvrCommon: the shared Delphi 13 code, tools and rules of the mvanrijnen projects (DesktopIconKeeper, RDCManagerX,
IPTVGateway, CoinTrader, AllArr). A library consumed as a git submodule at `3thParty\mvrCommon` on branch `stable`; no
releases. The house rules in `W:\CLAUDE.md` apply, with the additions below.

## Rules for this repository

- **Everything in this repository is English**: code comments, `///` XML docs, docs, issues, commit messages.
  (UI texts stay Dutch source resourcestrings with an English translation in `lang\en.po`, as in the projects.)
- Every change gets an issue in mvanrijnen/mvrCommon first and is closed from its commit (`Fixes #n`). Commits I
  write are authored `Claude <noreply@anthropic.com>` with the user as co-author.
- Add a line per change to `CHANGELOG.md` under "Unreleased"; mark an API change that breaks a consumer with
  **Breaking** and say what a consumer must change.
- `build.cmd` must pass before a push to `main`: tests Win64 + Win32, Linux64 compile check of `src\core`, no
  warnings or hints.
- `stable` only moves through `tools\promote-stable.ps1`. Never push to `stable` by hand, never force-push it.
- **Build-up phase (user decision 2026-12-12):** until the user says the base set of units is complete, keep
  `stable` equal to `main`: after every push to `main`, run `tools\promote-stable.ps1` right away. If it fails,
  fix `main` first; never leave `main` ahead of `stable` at the end of a session.
- Update `docs\units.md` (and the other docs when relevant) with every unit or API change.

## What belongs here

- Add code when a second project needs it, or when the same code already exists in two projects; and always for
  a fix in code that is general by nature.
- Keep it in the project when it carries app knowledge (names, schemas, settings, paths) or is tied to a
  third-party library that a project vendors itself (MARS, Indy, mORMot).
- In doubt: keep it local and add a candidate line under "Not (yet) shared" in `docs\units.md`.
- Something that does not meet this is refused politely and stays in the project.

## Code rules

- Folders and unit names: `src\core\mvr.Core.<Topic>.pas` (RTL only, must compile for Win32, Win64 and Linux64:
  Windows calls only inside `{$IFDEF MSWINDOWS}`), `src\win\mvr.Win.<Topic>.pas` (Windows only),
  `src\ui\mvr.UI.<Topic>.pas` (VCL). One topic per unit.
- No app knowledge in a shared unit: no app names, repository names, paths or settings files. They come in as
  parameters (see `TGitHubRepo`, `TPinnedDllSpec`, `TAppPaths.*(AAppName)`).
- No dependencies outside the RTL/VCL that ship with RAD Studio, except third-party code the user explicitly
  approved, vendored once in `3thParty\` with its licence and listed in `3thParty\DEPENDENCIES.md` (source, version,
  commit, licence, upgrade steps). Approved so far: VSoft.YAML for `mvr.Core.Config` (2026-12-13). Every unit that
  uses it, and every consumer that uses such a unit, credits it (link and licence) in its docs and README.
- No global state unless the topic needs it (the language catalogue, the console host) and it is documented in
  the unit header.
- Unit header: what it does, the origin in the projects, and the rules a caller must know.
- Naming per `W:\CLAUDE.md`: `A` params, `F` fields, `l` locals, `c`/`sc` constants, `rs` resourcestrings,
  `begin`/`end` always, no inline vars, scoped enums, one unit per line in uses.
- Every resourcestring use goes through `_()` (`mvr.Core.Lang`). Run `python tools\i18n.py update --root .
  --name mvrCommon --resource MVR_LANG_EN` and `check` after changing texts, and translate in `lang\en.po`.
- Every public unit gets tests in `tests\` (pure logic always; Windows calls where it can be done without side
  effects on the machine: never write to HKCU Run, the event log or start processes in tests).
- Compatibility: consumers pin `stable`. Prefer adding over changing; a breaking change needs a CHANGELOG entry
  and, in the same session, the fix in every consumer that uses it (or an issue in that consumer).

## Layout

| Path | Purpose |
|---|---|
| `src\core`, `src\win`, `src\ui` | The units (catalogue: `docs\units.md`) |
| `lang\en.po` | English catalogue, embedded by consumers as `MVR_LANG_EN` |
| `styles\` | VCL styles for `mvr.UI.Theme` |
| `tools\` | `NextVersion.ps1`, `Version.targets`, `DcuOutput.props`, `i18n.py`, `Release.psm1`, `sign-certumcloud.ps1`, `promote-stable.ps1`, `setup-consumer.ps1`, `new-project.ps1`, `consumers.json`, `ClaudeSessions.ps1` |
| `templates\` | `vcl-app\` (project template for a new VCL app, placeholder `MyApp`; `build.cmd` checks that it builds), `stats.yml`, the `mvrcommon` and `signed-release` skills and the CLAUDE.md section for consumers, `version.config.json` |
| `3thParty\` | Vendored third-party code (`DEPENDENCIES.md`): VSoft.YAML |
| `tests\` | DUnitX console runner `mvrCommonTests.dpr` |
| `docs\` | `units.md`, `consuming.md`, `conventions.md`, `tools.md` |

## Consumers on this machine

`tools\consumers.json` lists the projects and their build commands (used by `promote-stable.ps1`):
DesktopIconKeeper (`W:\DesktopIconKeeper`), RDCManagerX (`W:\RDCManagerX`), IPTVGateway (`W:\IPTVPlayLists`),
CoinTrader (`W:\CoinTrader`), AllArr (`W:\AllArr`). Never copy anything from a project's secret files (`secrets.txt` etc.) here.
