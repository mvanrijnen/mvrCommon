# mvrCommon

[![Delphi 13](https://img.shields.io/badge/Delphi-13-EE1F35?logo=delphi&logoColor=white)](https://www.embarcadero.com/products/delphi)
[![Built with Claude Code](https://img.shields.io/badge/Built%20with-Claude%20Code-D97757?logo=claude&logoColor=white)](https://claude.com/claude-code)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
![Platforms](https://img.shields.io/badge/platforms-Win64%20%7C%20Win32%20%7C%20Linux64-lightgrey)

The shared Delphi code, build tools and working rules of my other repositories. Code that each project used to
carry its own copy of now lives here, once, with tests:

| Project | What it is |
|---|---|
| [DesktopIconKeeper](https://github.com/mvanrijnen/DesktopIconKeeper) | Tray app that keeps desktop icon layouts per display configuration |
| [RDCManagerX](https://github.com/mvanrijnen/RDCManagerX) | Remote Desktop connection manager |
| [IPTVGateway](https://github.com/IPTVGateway/IPTVGateway) | IPTV playlist gateway (Windows service and Linux daemon) |
| CoinTrader | Crypto trading engine with a web UI (private) |

It is a library, not an application: there are no releases. The projects include it as a git submodule.

## What is in it

| Folder | Contents |
|---|---|
| `src/core` | `mvr.Core.*`: RTL only, cross-platform (Win32, Win64, Linux64): logging, log ring, atomic files and app folders, YAML config reader, UTC time, versions, update check (parsing), crypto, backoff, login throttle, URL checks, worker thread, callback guard, UI language |
| `src/win` | `mvr.Win.*`: Windows only: DLL planting protection, hash-pinned DLLs, WinHTTP GET, update check (download), autostart, single instance, shell helpers, console host, event log |
| `src/ui` | `mvr.UI.*`: VCL: light/dark/system theme |
| `styles` | The VCL styles for `mvr.UI.Theme` |
| `lang` | English catalogue of the units' Dutch UI texts |
| `tools` | Version numbering, DCU output, i18n, release helpers, promotion to `stable`, consumer setup, new project from the template, a launcher for one Claude Code session per project |
| `templates` | A project template for a new VCL app (`vcl-app`), GitHub workflow (download stats), Claude Code skills (`mvrcommon`, `signed-release`) and CLAUDE.md section for consuming projects |
| `3thParty` | Third-party code vendored once for all projects: [VSoft.YAML](https://github.com/VSoftTechnologies/VSoft.YAML) (Apache-2.0), the YAML parser of `mvr.Core.Config`; see [3thParty/DEPENDENCIES.md](3thParty/DEPENDENCIES.md) |
| `tests` | DUnitX tests of every unit |
| `docs` | [Units](docs/units.md), [using it in a project](docs/consuming.md), [conventions](docs/conventions.md), [tools](docs/tools.md) |

## Using it in a project

```
git submodule add -b stable https://github.com/mvanrijnen/mvrCommon.git 3thParty/mvrCommon
```

Add `3thParty\mvrCommon\src\core`, `...\src\win` and `...\src\ui` (as needed) to the project's unit search path.
`tools\setup-consumer.ps1` does the submodule, the Claude Code skills and the CLAUDE.md section in one go. The full
story is in [docs/consuming.md](docs/consuming.md).

## Starting a new project

`tools\new-project.ps1` creates a new Delphi VCL app (Win64) from `templates\vcl-app` that uses mvrCommon from
its first build:

```
powershell -File <mvrCommon checkout>\tools\new-project.ps1 -Name MyTool -ProjectDir C:\Projects\MyTool
```

It copies the template, replaces the placeholder `MyApp` with the name, runs `git init` and `setup-consumer.ps1`
(submodule on `stable`, skills, CLAUDE.md section). It commits and pushes nothing and creates no GitHub repository.
The new project has `mvr.Win.DllSearch` first in the dpr, theme and language applied before the first form, the
version resource, the language catalogues and the VCL styles, a DUnitX test project without VCL, `build.cmd` (app
plus tests, fails on warnings or hints), a release script that signs the exe, and a CLAUDE.md with the house rules. See
[docs/consuming.md](docs/consuming.md#starting-a-new-project).

## Connecting a project with Claude Code

For an existing project, paste this prompt into a Claude Code session in the project's folder (a new project starts
from the template above instead); the session connects the project by itself and reports which local code mvrCommon could replace. The same prompt, with an explanation, is in
[docs/connect-prompt.md](docs/connect-prompt.md).

```text
Connect this project to mvrCommon (https://github.com/mvanrijnen/mvrCommon), the shared Delphi code, tools and
rules of my projects. Work autonomously; follow this project's own CLAUDE.md for issues, commits and pushes.

0. New project (no code yet)? Do not connect by hand: create it from mvrCommon's template with
     powershell -File <mvrCommon checkout>\tools\new-project.ps1 -Name <Name> -ProjectDir <folder>
   It is connected from its first build; continue with step 3 (issue), 8 (build) and 9 (commit) only.
1. Preconditions. Run git status. If the working tree has uncommitted changes that are not yours, stop and tell
   me; do not mix them into this work. If 3thParty\mvrCommon (or <code root>\3thParty\mvrCommon) already exists
   as a submodule, only check and complete the steps below.
2. Find the code root: the folder that holds the .dproj files and the existing 3thParty folder (usually the
   repository root; for example backend\ in IPTVGateway). The submodule goes to <code root>\3thParty\mvrCommon.
3. Create an issue in this project's GitHub repository, in English: "Use the shared mvrCommon library".
4. Add the submodule and the Claude Code integration in one go, from the repository root:
     git submodule add -b stable https://github.com/mvanrijnen/mvrCommon.git <code root>/3thParty/mvrCommon
     powershell -File <code root>\3thParty\mvrCommon\tools\setup-consumer.ps1 -ProjectDir . -SubPath <code root>/3thParty/mvrCommon
   (leave -SubPath out when the code root is the repository root). This adds the mvrCommon section to CLAUDE.md
   and the skills .claude\skills\mvrcommon and .claude\skills\signed-release.
5. Read 3thParty\mvrCommon\CLAUDE.md, docs\units.md and docs\consuming.md.
6. Unit search path, relative to each .dproj (DCC_UnitSearchPath of the base configuration), and in any build
   script that calls dcc directly (-U):
     src\core   always (cross-platform; the only folder for Linux64 or other non-Windows targets)
     src\win    Windows targets
     src\ui     VCL apps
     3thParty\VSoft.YAML\Source   only when the project uses mvr.Core.Config (YAML configs); credit VSoft.YAML
                                 (https://github.com/VSoftTechnologies/VSoft.YAML, Apache-2.0) in step 7
7. If the project keeps a list of third-party code (3thParty\DEPENDENCIES.md or similar), add an mvrCommon entry:
   git submodule on branch stable, MIT, the search paths, "update with /mvrcommon update, never edit it here".
   If the project's docs explain how to build or clone, add "git clone --recurse-submodules" there.
8. Build every project (.dproj) and run the tests, the way this project's CLAUDE.md says. Do not start server
   exes from a tool if CLAUDE.md forbids it. There must be no new warnings or hints. A locked output exe (the
   app is running) is not a failure of this change: say so instead of stopping the app.
9. Commit (only the files of this change: .gitmodules, the submodule, CLAUDE.md, the skills, the .dproj files,
   build scripts and docs you changed) with "Fixes #<issue>", in English, following this project's commit rules.
   Push only if this project's rules allow it and the branch has no other unpushed commits that are not yours;
   otherwise tell me.
10. Report to me, in Dutch: what you changed, the build and test results, and a list of local units or code in
    this project that an mvrCommon unit could replace (from the "Replaces" column of docs\units.md and by
    reading the code), each with the mvrCommon unit and the differences that need attention. Do not migrate
    anything yet: every migration is a separate issue and commit later.

Rules from now on, in every session of this project: before writing a general helper, look in mvrCommon; shared
code is changed in mvrCommon itself (its CLAUDE.md), never in a copy here; move code to mvrCommon when a second
project needs it or it already exists in two projects, but keep app-specific code and code tied to a vendored
third-party library here (in doubt: keep it local and add a candidate line to mvrCommon's docs\units.md); commit
only submodule pointers that are on mvrCommon's stable branch. Code, comments and everything on GitHub in
English; talk to me in Dutch.
```

## Branches

- `main`: development. Every change has an issue and is tested with `build.cmd`.
- `stable`: what the projects use. It only moves forward through `tools\promote-stable.ps1`, after the tests pass
  and every project on the build machine compiles against the new `main`.

**For now** (while the base set of units is being built up) `stable` is kept equal to `main`: every push to
`main` is promoted right away, still through `tools\promote-stable.ps1`. Once the base is complete, `stable`
will lag behind `main` until a set of changes is ready.

## Building and testing

`build.cmd` builds the DUnitX tests for Win64 and Win32 and runs them, compiles every `src\core` unit for
Linux64, and generates and builds the project template (app and tests). It fails on any warning or hint. It needs
RAD Studio 13 (DUnitX ships with it).

## Contributors

- [Maurits van Rijnen](https://github.com/mvanrijnen)
- [Claude](https://claude.com/claude-code) (Anthropic): co-developer; extracted, generalised and tested the shared units

## License

[MIT](LICENSE). Third-party code keeps its own licence: [VSoft.YAML](https://github.com/VSoftTechnologies/VSoft.YAML)
by VSoft Technologies is Apache-2.0 (`3thParty/VSoft.YAML/LICENSE`).
