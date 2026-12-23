# Tests the text in the version resource of tools\NextVersion.ps1: generates an .rc in a scratch folder in %TEMP%,
# compiles it with brcc32 and looks for the texts in the .res. Run by build.cmd; exit code 1 on a failure.

param([Parameter(Mandatory = $true)][string]$BdsBin)

$ErrorActionPreference = 'Stop'
$script = Join-Path $PSScriptRoot '..\tools\NextVersion.ps1'
$base = Join-Path ([IO.Path]::GetTempPath()) ('mvrCommon-version-' + [guid]::NewGuid().ToString('N'))
$failures = 0

# This file stays ASCII: Windows PowerShell reads a script without BOM in the system code page.
$company = 'Caf' + [char]0xE9 + ' ' + [char]0xA9
$description = 'Pay ' + [char]0x20AC + ' now'

New-Item -ItemType Directory $base | Out-Null
try {
  $json = @{ name = 'Example'; company = $company; description = $description; copyright = 'Example' } | ConvertTo-Json
  [IO.File]::WriteAllText("$base\version.config.json", $json, (New-Object Text.UTF8Encoding($false)))
  # From the project folder with a relative path, as the build cmd of a project does.
  Push-Location $base
  try {
    & powershell -NoProfile -ExecutionPolicy Bypass -File $script -ProjectDir . | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "NextVersion.ps1 failed ($LASTEXITCODE)" }
    & "$BdsBin\brcc32.exe" '-foExample.res' 'Example.VersionInfo.rc' | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "brcc32 failed ($LASTEXITCODE)" }
  }
  finally { Pop-Location }
  $hex = [BitConverter]::ToString([IO.File]::ReadAllBytes("$base\Example.res"))
  # The second text: a character outside Latin-1 becomes a question mark, never a control character.
  foreach ($text in $company, 'Pay ? now') {
    if ($hex.Contains([BitConverter]::ToString([Text.Encoding]::Unicode.GetBytes($text)))) { "ok      version text '$text'" }
    else { "FAILED  version text '$text'"; $failures++ }
  }
}
finally { Remove-Item -Recurse -Force $base }
if ($failures -gt 0) { exit 1 }
