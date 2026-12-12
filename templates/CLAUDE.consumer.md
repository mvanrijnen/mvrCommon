## mvrCommon (shared code)

<!-- mvrCommon:begin (maintained by 3thParty\mvrCommon\tools\setup-consumer.ps1) -->
- Shared units, tools and rules come from **mvrCommon** (https://github.com/mvanrijnen/mvrCommon), a git submodule
  at `3thParty\mvrCommon` that tracks branch `stable`. Clone with `git clone --recurse-submodules`, or run
  `git submodule update --init` after a plain clone.
- Before writing a helper (log, atomic file write, version compare, update check, crypto, HTTPS GET, autostart,
  theme, worker thread, console host, URL checks, login throttle), look in `3thParty\mvrCommon\docs\units.md`
  and use the shared unit. Unit search path: `3thParty\mvrCommon\src\core` (cross-platform), `...\src\win`
  (Windows), `...\src\ui` (VCL).
- Changes to shared code are made in mvrCommon itself (its `CLAUDE.md` has the rules), never in a local copy.
  The `/mvrcommon` skill (`.claude\skills\mvrcommon`) has the steps for status, update and changes.
- Commit only submodule pointers that are on mvrCommon's `stable` branch, each in its own commit.
- UI texts of mvrCommon units: the .rc embeds `3thParty\mvrCommon\lang\en.po` as `MVR_LANG_EN RCDATA` next to the
  project's own `LANG_EN` (only when the project uses `mvr.Core.Lang`).
<!-- mvrCommon:end -->
