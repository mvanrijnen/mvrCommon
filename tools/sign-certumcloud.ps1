# Authenticode signing of release files (exe, setup.exe and its uninstaller, msi) with a cloud code-signing
# certificate. Called by a project's release scripts; Inno Setup calls it through its SignTool directive.
#
# Made for Certum "Open Source Code Signing in the Cloud" (SimplySign): SimplySign Desktop must be running and logged
# in (code from the phone app); it puts the certificate in the Windows certificate store, so signtool finds it by
# thumbprint. Any certificate in the store works the same way (only the default timestamp server is Certum's).
#
# Nothing about the certificate is in git. The thumbprint comes from the first of:
#   1. the environment variable MVR_SIGN_THUMBPRINT
#   2. -ConfigFile, a project's own git-ignored file (when given and present)
#   3. %APPDATA%\mvrCommon\signing.json, per user: one certificate serves every project
# A settings file: {"thumbprint": "<SHA-1 thumbprint>", "timestampUrl": "http://time.certum.pl"} (timestampUrl optional).
# Without a thumbprint nothing is signed: -IsConfigured prints "no" and signing a file only prints a note, so a build
# without the certificate still works.
#
#   sign-certumcloud.ps1 -IsConfigured [-ConfigFile <file>]
#   sign-certumcloud.ps1 -Description <product> [-Url <url>] [-ConfigFile <file>] <file> [<file> ...]
#     signs (SHA-256, RFC 3161 timestamp) and verifies each file; stops on any error
[CmdletBinding(PositionalBinding = $false)]
param(
  [switch]$IsConfigured,
  [string]$Description,
  [string]$Url,
  [string]$ConfigFile,
  [Parameter(ValueFromRemainingArguments = $true)][string[]]$Files
)

$ErrorActionPreference = 'Stop'

function Read-SigningFile([string]$Path) {
  if (-not $Path -or -not (Test-Path -LiteralPath $Path)) { return $null }
  return Get-Content -Raw -LiteralPath $Path | ConvertFrom-Json
}

function Get-SigningConfig {
  $thumbprint = $env:MVR_SIGN_THUMBPRINT
  $timestampUrl = $null
  $userFile = if ($env:APPDATA) { Join-Path $env:APPDATA 'mvrCommon\signing.json' } else { $null }
  foreach ($json in @((Read-SigningFile $ConfigFile), (Read-SigningFile $userFile))) {
    if (-not $json) { continue }
    $has = { param($name) $json.PSObject.Properties.Name -contains $name -and $json.$name }
    if (-not $thumbprint -and (& $has 'thumbprint')) { $thumbprint = [string]$json.thumbprint }
    if (-not $timestampUrl -and (& $has 'timestampUrl')) { $timestampUrl = [string]$json.timestampUrl }
  }
  if (-not $timestampUrl) { $timestampUrl = 'http://time.certum.pl' }
  if ($thumbprint) { $thumbprint = ($thumbprint -replace '[^0-9A-Fa-f]', '').ToUpper() }
  if ($thumbprint -and $thumbprint.Length -ne 40) { throw "Signing thumbprint must be 40 hex characters (SHA-1), got '$thumbprint'" }
  return [pscustomobject]@{ Thumbprint = $thumbprint; TimestampUrl = $timestampUrl }
}

function Find-SignTool {
  $kits = "${env:ProgramFiles(x86)}\Windows Kits\10\bin"
  if (Test-Path $kits) {
    $found = Get-ChildItem $kits -Directory | Where-Object { $_.Name -match '^\d+\.' } | Sort-Object { [version]$_.Name } -Descending |
      ForEach-Object { Join-Path $_.FullName 'x64\signtool.exe' } | Where-Object { Test-Path $_ } | Select-Object -First 1
    if ($found) { return $found }
  }
  $cmd = Get-Command signtool.exe -ErrorAction SilentlyContinue
  if ($cmd) { return $cmd.Source }
  throw 'signtool.exe not found: install the Windows SDK (signing tools)'
}

$config = Get-SigningConfig
if ($IsConfigured) {
  if ($config.Thumbprint) { 'yes' } else { 'no' }
  exit 0
}
if (-not $Files) { throw 'No files to sign' }
if (-not $config.Thumbprint) {
  Write-Output "Not signed (no certificate configured): $($Files -join ', ')"
  exit 0
}
if (-not $Description) { throw '-Description (the product name shown in the signature) is required' }

$signtool = Find-SignTool
$extra = @()
if ($Url) { $extra = @('/du', $Url) }
foreach ($file in $Files) {
  if (-not (Test-Path -LiteralPath $file)) { throw "File to sign not found: $file" }
  & $signtool sign /sha1 $config.Thumbprint /fd SHA256 /tr $config.TimestampUrl /td SHA256 /d $Description @extra $file
  if ($LASTEXITCODE -ne 0) { throw "signtool sign failed for $file ($LASTEXITCODE). Is SimplySign Desktop running and logged in?" }
  & $signtool verify /pa $file | Out-Null
  if ($LASTEXITCODE -ne 0) { throw "Signature of $file does not verify ($LASTEXITCODE)" }
  Write-Output "Signed: $file"
}
