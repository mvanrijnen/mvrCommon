# Third-party code in mvrCommon

mvrCommon is RTL/VCL only, with one exception the user decided on (2026-12-13): the YAML parser below, for
`mvr.Core.Config`. It is vendored here once, so every project gets the same version through the submodule.

## VSoft.YAML (YAML 1.2, JSON and JSON5 parser and writer), vendored

| | |
|---|---|
| Folder | `3thParty\VSoft.YAML` |
| Upstream | https://github.com/VSoftTechnologies/VSoft.YAML (Vincent Parrett, VSoft Technologies) |
| Version | v1.4.2-52-gca971d6 (main, 2026-11-27) |
| Commit | ca971d64607328968ab48906479fb15818c26e15 |
| Licence | Apache License 2.0 (`VSoft.YAML\LICENSE`); upstream has no NOTICE file |
| Used by | `mvr.Core.Config` |

Only `Source\*.pas`, `Source\VSoft.YAML.inc` and `LICENSE` are vendored, unchanged. Pure RTL: it compiles for Win32,
Win64 and Linux64.

Search path: a project that uses `mvr.Core.Config` adds `3thParty\mvrCommon\3thParty\VSoft.YAML\Source` to its unit
search path (and to `-I` in a dcc build cmd, for `VSoft.YAML.inc`).

**Credit:** every project that uses `mvr.Core.Config` names VSoft.YAML (link and licence) in its own
`3thParty\DEPENDENCIES.md` (or equivalent) and in its README.

### Upgrading

Clone outside the repository (`git clone https://github.com/VSoftTechnologies/VSoft.YAML.git`), check out the new
tag or commit, replace `Source\*.pas`, `Source\VSoft.YAML.inc` and `LICENSE`, update the table above, run `build.cmd`
(tests Win64/Win32 and the Linux64 compile check) and note the upgrade in `CHANGELOG.md`.
