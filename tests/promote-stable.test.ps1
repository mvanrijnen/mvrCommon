# Tests tools\promote-stable.ps1 against scratch repositories in %TEMP%: a stub mvrCommon with a local bare "origin", one
# consumer, and a stub rsvars.bat. Nothing outside that folder is touched. Run by build.cmd; exit code 1 on a failure.

$ErrorActionPreference = 'Stop'
$source = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$base = Join-Path ([IO.Path]::GetTempPath()) ('mvrCommon-promote-' + [guid]::NewGuid().ToString('N'))
$root = Join-Path $base 'root'
$origin = Join-Path $base 'origin.git'
$consumer = Join-Path $base 'consumer'
$sub = Join-Path $consumer 'mvrCommon'
$builtFile = Join-Path $consumer 'built.txt'
$script:failures = 0

function Git-Ok {
  & git -c user.name=test -c user.email=test@example.com -c core.autocrlf=false -c core.safecrlf=false @args
  if ($LASTEXITCODE -ne 0) { throw "git $args failed ($LASTEXITCODE)" }
}

function Assert([bool]$Condition, [string]$Name) {
  if ($Condition) { Write-Output "ok      $Name" }
  else { Write-Output "FAILED  $Name"; $script:failures++ }
}

# Runs the script in its own process. Returns its exit code; the output goes to a log for a failing test.
function Invoke-Promote {
  $log = Join-Path $base 'promote.txt'
  Remove-Item $builtFile -ErrorAction SilentlyContinue
  & cmd /c "powershell -NoProfile -ExecutionPolicy Bypass -File `"$root\tools\promote-stable.ps1`" >`"$log`" 2>&1"
  return $LASTEXITCODE
}

function Get-Stable { return Git-Ok -C $origin rev-parse refs/heads/stable }

$previousConfig = $env:DELPHI_BUILD_CONFIG_PATH
try {
  # The stub mvrCommon: the real tools, a build.cmd that does nothing, and one consumer.
  New-Item -ItemType Directory -Force "$root\tools", "$root\lang", "$base\delphi\bin", $consumer | Out-Null
  Copy-Item "$source\tools\promote-stable.ps1", "$source\tools\i18n.py" "$root\tools"
  [IO.File]::WriteAllText("$root\build.cmd", "@exit /b 0`r`n")
  [IO.File]::WriteAllText("$root\a.txt", "old`n")
  $entry = @{ name = 'Consumer'; path = $consumer; submodule = 'mvrCommon'; build = 'git -C mvrCommon rev-parse HEAD>built.txt' }
  [IO.File]::WriteAllText("$root\tools\consumers.json", (ConvertTo-Json @($entry)))
  [IO.File]::WriteAllText("$base\delphi\bin\rsvars.bat", "@exit /b 0`r`n")
  [IO.File]::WriteAllText("$base\build_d13.ini", "DELPHI_ROOT=$base\delphi`r`n")
  $env:DELPHI_BUILD_CONFIG_PATH = $base

  Git-Ok init -q --bare $origin
  Git-Ok init -q -b main $root
  Git-Ok -C $root config core.autocrlf false
  Git-Ok -C $root add -A
  Git-Ok -C $root commit -q -m old
  Git-Ok -C $root remote add origin $origin
  Git-Ok -C $root push -q origin main main:stable
  Git-Ok clone -q -b main $origin $sub
  Git-Ok -C $sub config core.autocrlf false
  $old = Git-Ok -C $root rev-parse HEAD
  [IO.File]::WriteAllText("$root\a.txt", "new`n")
  Git-Ok -C $root commit -q -a -m new
  Git-Ok -C $root push -q origin main
  $new = Git-Ok -C $root rev-parse HEAD

  # A submodule with local changes refuses the checkout: nothing is built or promoted, the changes stay.
  [IO.File]::WriteAllText("$sub\a.txt", "local edit`n")
  Assert ((Invoke-Promote) -ne 0) 'dirty submodule: the script fails'
  Assert (-not (Test-Path $builtFile)) 'dirty submodule: the consumer is not built against its old commit'
  Assert ((Get-Stable) -eq $old) 'dirty submodule: stable stays'
  Assert ([IO.File]::ReadAllText("$sub\a.txt") -eq "local edit`n") 'dirty submodule: the local changes stay'
  Git-Ok -C $sub checkout -q -- a.txt

  # main is checked out in another worktree, so checkout main fails: the current branch must not be promoted.
  Git-Ok -C $root checkout -q -b feature
  Git-Ok -C $root commit -q --allow-empty -m feature
  Git-Ok -C $root worktree add -q "$base\worktree" main
  Assert ((Invoke-Promote) -ne 0) 'main not available: the script fails'
  Assert ((Get-Stable) -eq $old) 'main not available: stable stays'
  Git-Ok -C $root worktree remove "$base\worktree"
  Git-Ok -C $root checkout -q main

  # origin cannot be reached.
  Git-Ok -C $root remote set-url origin "$base\missing.git"
  Assert ((Invoke-Promote) -ne 0) 'fetch fails: the script fails'
  Assert (-not (Test-Path $builtFile)) 'fetch fails: nothing is built'
  Git-Ok -C $root remote set-url origin $origin

  # The normal run.
  $code = Invoke-Promote
  Assert ($code -eq 0) 'normal run: succeeds'
  if ($code -ne 0) { Get-Content "$base\promote.txt" }
  Assert ((Test-Path $builtFile) -and ((Get-Content $builtFile -Raw).Trim() -eq $new)) 'normal run: the consumer is built against main'
  Assert ((Get-Stable) -eq $new) 'normal run: stable is main'
  Assert ((Git-Ok -C $sub rev-parse HEAD) -eq $old) 'normal run: the submodule is put back'
}
finally {
  $env:DELPHI_BUILD_CONFIG_PATH = $previousConfig
  # Only the folder this run created.
  Remove-Item -LiteralPath $base -Recurse -Force -ErrorAction SilentlyContinue
}
if ($script:failures -gt 0) { Write-Output "$($script:failures) failed"; exit 1 }
exit 0
