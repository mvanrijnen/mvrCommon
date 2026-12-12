# Promotes main to stable: the branch the consuming projects' submodules track.
#
#   powershell -File tools\promote-stable.ps1 [-SkipConsumers] [-DryRun]
#
# Steps (it stops at the first failure and promotes nothing):
#   1. The working tree is clean and main equals origin/main.
#   2. build.cmd: compiles every unit (Win64, and Win32 for the cross-platform core) and runs the DUnitX tests.
#   3. python tools\i18n.py check (every mvrCommon resourcestring has an English translation).
#   4. Unless -SkipConsumers: every consumer listed in tools\consumers.json that has a checkout on this machine is
#      built against THIS main (its submodule is temporarily pointed at the local main commit, then restored).
#      consumers.json: name, path, submodule (relative to path) and build (a command run in path after rsvars.bat;
#      prefix a cmd file in that folder with .\). Debug builds and test projects are preferred: they do not
#      replace exes the user runs or deploys, and a running exe would block its own rebuild.
#   5. stable := main (fast-forward only) and push.
#
# Origin: new in mvrCommon.

param(
  [switch]$SkipConsumers,
  [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
Push-Location $root
try {
  if (git status --porcelain) { throw 'The working tree is not clean.' }
  git fetch origin --quiet
  if ((git rev-parse main) -ne (git rev-parse origin/main)) { throw 'main differs from origin/main: push or pull first.' }
  git checkout main --quiet
  $commit = git rev-parse HEAD

  & cmd /c "`"$root\build.cmd`""
  if ($LASTEXITCODE -ne 0) { throw "build.cmd failed ($LASTEXITCODE)" }

  & python (Join-Path $root 'tools\i18n.py') check --root $root --name mvrCommon --resource MVR_LANG_EN
  if ($LASTEXITCODE -ne 0) { throw 'i18n check failed' }

  if (-not $SkipConsumers) {
    $ini = if ($env:DELPHI_BUILD_CONFIG_PATH) { $env:DELPHI_BUILD_CONFIG_PATH } else { 'D:\Data' }
    $delphiRoot = ((Get-Content (Join-Path $ini 'build_d13.ini')) | Where-Object { $_ -like 'DELPHI_ROOT=*' }) -replace '^DELPHI_ROOT=', ''
    $rsvars = Join-Path $delphiRoot 'bin\rsvars.bat'
    $consumers = Get-Content (Join-Path $PSScriptRoot 'consumers.json') -Raw | ConvertFrom-Json
    foreach ($consumer in $consumers) {
      if (-not (Test-Path $consumer.path)) { Write-Output "skip $($consumer.name): no checkout at $($consumer.path)"; continue }
      $sub = Join-Path $consumer.path $consumer.submodule
      if (-not (Test-Path (Join-Path $sub '.git'))) { Write-Output "skip $($consumer.name): no mvrCommon submodule"; continue }
      $previous = git -C $sub rev-parse HEAD
      try {
        git -C $sub fetch $root $commit --quiet
        git -C $sub checkout $commit --quiet
        Write-Output "build $($consumer.name) against $commit"
        # rsvars.bat puts msbuild and the Delphi variables on the PATH (path from D:\Data\build_d13.ini).
        & cmd /c "call `"$rsvars`" >nul && cd /d `"$($consumer.path)`" && $($consumer.build)"
        if ($LASTEXITCODE -ne 0) { throw "$($consumer.name) does not build against main ($LASTEXITCODE)" }
      }
      finally {
        git -C $sub checkout $previous --quiet
      }
    }
  }

  if ($DryRun) { Write-Output "Dry run: stable would move to $commit"; return }
  git push origin "${commit}:refs/heads/stable"
  if ($LASTEXITCODE -ne 0) { throw 'push to stable failed (not a fast-forward?)' }
  Write-Output "stable = $commit"
}
finally {
  Pop-Location
}
