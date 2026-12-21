# MyApp

![Delphi](https://img.shields.io/badge/Delphi-13-EE1F35?logo=delphi&logoColor=white)
![Platform](https://img.shields.io/badge/platform-Windows%20x64-0078D6)

One paragraph about what MyApp does.

## Building

```
git clone --recurse-submodules <repo url>
build.cmd
```

`build.cmd [Debug|Release]` builds the app and the tests (Win64) and runs the tests. It needs RAD Studio 13 and
the shared [mvrCommon](https://github.com/mvanrijnen/mvrCommon) library in `3thParty\mvrCommon` (a git submodule
on its `stable` branch: `git submodule update --init` after a plain clone).

Releases come from `Tools\make-release.ps1`: a portable zip with the signed exe, `version.json` and
`SHA256SUMS.txt`.
