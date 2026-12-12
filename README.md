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
| `src/core` | `mvr.Core.*`: RTL only, cross-platform (Win32, Win64, Linux64): logging, log ring, atomic files and app folders, UTC time, versions, update check (parsing), crypto, backoff, login throttle, URL checks, worker thread, callback guard, UI language |
| `src/win` | `mvr.Win.*`: Windows only: DLL planting protection, hash-pinned DLLs, WinHTTP GET, update check (download), autostart, single instance, shell helpers, console host, event log |
| `src/ui` | `mvr.UI.*`: VCL: light/dark/system theme |
| `styles` | The VCL styles for `mvr.UI.Theme` |
| `lang` | English catalogue of the units' Dutch UI texts |
| `tools` | Version numbering, DCU output, i18n, release helpers, promotion to `stable`, consumer setup |
| `templates` | GitHub workflow (download stats), Claude Code skill and CLAUDE.md section for consuming projects |
| `tests` | DUnitX tests of every unit |
| `docs` | [Units](docs/units.md), [using it in a project](docs/consuming.md), [conventions](docs/conventions.md), [tools](docs/tools.md) |

## Using it in a project

```
git submodule add -b stable https://github.com/mvanrijnen/mvrCommon.git 3thParty/mvrCommon
```

Add `3thParty\mvrCommon\src\core`, `...\src\win` and `...\src\ui` (as needed) to the project's unit search path.
`tools\setup-consumer.ps1` does the submodule, the Claude Code skill and the CLAUDE.md section in one go. The full
story is in [docs/consuming.md](docs/consuming.md).

## Branches

- `main`: development. Every change has an issue and is tested with `build.cmd`.
- `stable`: what the projects use. It only moves forward through `tools\promote-stable.ps1`, after the tests pass
  and every project on the build machine compiles against the new `main`.

**For now** (while the base set of units is being built up) `stable` is kept equal to `main`: every push to
`main` is promoted right away, still through `tools\promote-stable.ps1`. Once the base is complete, `stable`
will lag behind `main` until a set of changes is ready.

## Building and testing

`build.cmd` builds the DUnitX tests for Win64 and Win32 and runs them, and compiles every `src\core` unit for
Linux64. It fails on any warning or hint. It needs RAD Studio 13 (DUnitX ships with it).

## Contributors

- [Maurits van Rijnen](https://github.com/mvanrijnen)
- [Claude](https://claude.com/claude-code) (Anthropic): co-developer; extracted, generalised and tested the shared units

## License

[MIT](LICENSE)
