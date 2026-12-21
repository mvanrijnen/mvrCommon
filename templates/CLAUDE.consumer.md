## mvrCommon (shared code)

<!-- mvrCommon:begin (maintained by 3thParty\mvrCommon\tools\setup-consumer.ps1) -->
- Shared units, tools and rules come from **mvrCommon** (https://github.com/mvanrijnen/mvrCommon), a git submodule
  at `3thParty\mvrCommon` that tracks branch `stable`. Clone with `git clone --recurse-submodules`, or run
  `git submodule update --init` after a plain clone.
- Before writing a helper (log, atomic file write, version compare, update check, crypto, HTTPS GET, autostart,
  theme, worker thread, console host, URL checks, login throttle), look in `3thParty\mvrCommon\docs\units.md`
  and use the shared unit. Unit search path: `3thParty\mvrCommon\src\core` (cross-platform), `...\src\win`
  (Windows), `...\src\ui` (VCL).
- Configs in YAML: `mvr.Core.Config` (properties mapped onto a YAML file). Secrets never go in the YAML: write
  `${name}` and put `name: value` in `secrets.txt` next to it (git-ignored), or name another file with `secrets:`. It needs the search path
  `3thParty\mvrCommon\3thParty\VSoft.YAML\Source`, and the project credits VSoft.YAML
  (https://github.com/VSoftTechnologies/VSoft.YAML, Apache-2.0) in its `3thParty\DEPENDENCIES.md` and README.
- Changes to shared code are made in mvrCommon itself (its `CLAUDE.md` has the rules), never in a local copy.
  The `/mvrcommon` skill (`.claude\skills\mvrcommon`) has the steps for status, update and changes.
- **When to add something to mvrCommon:** when a second project needs it, or the same code already exists in two
  projects; and always for a fix in code that is general by nature. Keep it in the project when it carries app
  knowledge (names, schemas, settings, paths) or is tied to a third-party library that a project vendors itself
  (MARS, Indy, mORMot). In doubt: keep it local and add a candidate line under "Not (yet) shared" in
  mvrCommon's `docs\units.md`.
- Commit only submodule pointers that are on mvrCommon's `stable` branch, each in its own commit.
- **Signed releases:** every published Windows binary (exe, setup.exe and its uninstaller, msi) is signed with
  `3thParty\mvrCommon\tools\sign-certumcloud.ps1` (Authenticode, SHA-256, timestamp) from the release script; the
  SHA-256 sums are of the signed files. Nothing about the certificate goes into git (thumbprint in
  `MVR_SIGN_THUMBPRINT` or `%APPDATA%\mvrCommon\signing.json`); without one nothing is signed and the build works.
  The `/signed-release` skill (`.claude\skills\signed-release`) has the steps for a (test) release and the checks.
- UI texts of mvrCommon units: the .rc embeds `3thParty\mvrCommon\lang\en.po` as `MVR_LANG_EN RCDATA` next to the
  project's own `LANG_EN` (only when the project uses `mvr.Core.Lang`).
<!-- mvrCommon:end -->
