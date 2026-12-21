# Creates a new Delphi VCL app (Win64) from templates\vcl-app that uses mvrCommon from its first build.
#
#   powershell -File <mvrCommon>\tools\new-project.ps1 -Name MyTool -ProjectDir C:\Projects\MyTool
#
# 1. Copies templates\vcl-app to -ProjectDir (which must not exist or be empty).
# 2. Replaces the placeholder "MyApp" (case-sensitive) in file names and file contents with -Name, {{YEAR}} with the
#    current year (LICENSE), and gives every .dproj a new ProjectGuid. Byte order marks and line endings of each file are kept.
# 3. git init (branch main) and tools\setup-consumer.ps1: the mvrCommon submodule on branch stable at
#    3thParty\mvrCommon, the /mvrcommon skill and the mvrCommon section in CLAUDE.md.
#
# It commits nothing, pushes nothing and creates no GitHub repository: that is the user's call.
#
# -CommonPath <folder> links 3thParty\mvrCommon to a local mvrCommon (directory junction) instead of adding the
# submodule. Only for mvrCommon's own build.cmd, which checks that the template still builds against the working
# copy.

param(
  [Parameter(Mandatory = $true)][string]$Name,
  [Parameter(Mandatory = $true)][string]$ProjectDir,
  [string]$CommonPath
)

$ErrorActionPreference = 'Stop'
$placeholder = 'MyApp'
$common = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$template = Join-Path $common 'templates\vcl-app'

if ($Name -notmatch '^[A-Za-z_][A-Za-z0-9_]*$') { throw "-Name '$Name' is not a valid Delphi identifier." }
if ($Name -ceq $placeholder) { throw "-Name must differ from the placeholder '$placeholder'." }
if ((Test-Path $ProjectDir) -and (Get-ChildItem -Force $ProjectDir | Select-Object -First 1)) {
  throw "$ProjectDir exists and is not empty."
}
New-Item -ItemType Directory -Force $ProjectDir | Out-Null
$project = (Resolve-Path $ProjectDir).Path

# 1 + 2. Copy with renamed paths and replaced contents. Build output and generated files of the template folder
# (when someone built it in place) are skipped.
$skip = '\\(Win64|Win32|__history|__recovery|__pycache__|3thParty)(\\|$)|\\(BuildNumber\.json|Version\.rc)$|\.(res|dcu|local|identcache|dsk)$'
$textExt = @('.pas', '.dpr', '.dproj', '.dfm', '.rc', '.po', '.json', '.cmd', '.md', '.ps1', '.gitignore', '.gitattributes', 'LICENSE')
$utf8 = New-Object Text.UTF8Encoding($false)
foreach ($file in Get-ChildItem -Path $template -Recurse -File -Force) {
  $relative = $file.FullName.Substring($template.Length)
  if ($relative -match $skip) { continue }
  $target = Join-Path $project ($relative.TrimStart('\').Replace($placeholder, $Name))
  New-Item -ItemType Directory -Force (Split-Path $target) | Out-Null
  $isText = ($textExt -contains $file.Extension) -or ($textExt -contains $file.Name)
  if (-not $isText) {
    Copy-Item $file.FullName $target
    continue
  }
  $bytes = [IO.File]::ReadAllBytes($file.FullName)
  $hasBom = ($bytes.Length -ge 3) -and ($bytes[0] -eq 0xEF) -and ($bytes[1] -eq 0xBB) -and ($bytes[2] -eq 0xBF)
  $offset = if ($hasBom) { 3 } else { 0 }
  $text = $utf8.GetString($bytes, $offset, $bytes.Length - $offset).Replace($placeholder, $Name)
  $text = $text.Replace('{{YEAR}}', (Get-Date).Year.ToString())
  if ($file.Extension -eq '.dproj') {
    $text = [regex]::Replace($text, '<ProjectGuid>\{[0-9A-Fa-f-]+\}</ProjectGuid>',
      { param($m) '<ProjectGuid>{' + [guid]::NewGuid().ToString().ToUpper() + '}</ProjectGuid>' })
  }
  $out = $utf8.GetBytes($text)
  if ($hasBom) { $out = [byte[]](@(0xEF, 0xBB, 0xBF) + $out) }
  [IO.File]::WriteAllBytes($target, $out)
}
Write-Output "template: copied to $project ($placeholder -> $Name)"

# 3. Git and mvrCommon.
& git -C $project init -q -b main
if ($LASTEXITCODE -ne 0) { throw "git init failed ($LASTEXITCODE)" }
if ($CommonPath) {
  $link = Join-Path $project '3thParty\mvrCommon'
  New-Item -ItemType Directory -Force (Split-Path $link) | Out-Null
  New-Item -ItemType Junction -Path $link -Target (Resolve-Path $CommonPath).Path | Out-Null
  Write-Output "mvrCommon: junction to $CommonPath (no submodule)"
  & (Join-Path $PSScriptRoot 'setup-consumer.ps1') -ProjectDir $project -NoSubmodule
}
else {
  & (Join-Path $PSScriptRoot 'setup-consumer.ps1') -ProjectDir $project
}

# setup-consumer.ps1 writes LF; the project uses CRLF in its working tree (.gitattributes).
$claude = Join-Path $project 'CLAUDE.md'
$text = [IO.File]::ReadAllText($claude, $utf8) -replace "`r?`n", "`r`n"
[IO.File]::WriteAllText($claude, $text, $utf8)

Write-Output ''
Write-Output "Next steps in ${project}:"
Write-Output '  build.cmd                       build app and tests, run the tests'
Write-Output '  CLAUDE.md, README.md            describe the app in the first lines'
Write-Output '  version.config.json             description; "counter": "daily" for a build number per day'
Write-Output '  git add -A; git commit          first commit (nothing is committed yet)'
Write-Output '  gh repo create                  only when you want it on GitHub'
