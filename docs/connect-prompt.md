# Prompt: connect a project to mvrCommon

Paste the prompt below into a Claude Code session that runs in the project's folder. The session connects the
project to mvrCommon by itself: submodule, search paths, resources, CLAUDE.md section and the `/mvrcommon` skill.
It then builds and commits following the project's own rules. It does not migrate any code yet; it reports the
candidates for that. For a project that does not exist yet, step 0 makes it from the project template
(`tools\new-project.ps1`, see [consuming.md](consuming.md#starting-a-new-project)) instead.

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
