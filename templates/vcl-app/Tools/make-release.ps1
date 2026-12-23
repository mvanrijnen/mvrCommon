# Builds Release (app and tests, build.cmd) and makes the release files in Win64\Release\dist:
#   MyApp-<version>-win64-portable.zip   MyApp.exe + LICENSE (the exe is never published on its own)
#   version.json                         the small asset an update check downloads first (mvr.Win.UpdateCheck);
#                                        GitHub counts its downloads. Not in SHA256SUMS.txt.
#   SHA256SUMS.txt                       SHA-256 of the release files
#
#   Tools\make-release.ps1 [-NoBuild] [-Publish] [-Notes <text>]
#
# Signing: with a configured certificate (mvrCommon's tools\sign-certumcloud.ps1: MVR_SIGN_THUMBPRINT or
# %APPDATA%\mvrCommon\signing.json, never in git; for the Certum cloud certificate SimplySign Desktop running and
# logged in) the exe is signed before it is packed, with an RFC 3161 timestamp; the SHA-256 sums are of the signed
# files. Without a certificate nothing is signed and the release still builds.
# A setup.exe (Inno Setup 6) and an MSI (WiX 5) are added later when the app needs them; sign both the same way
# (see DesktopIconKeeper's tools\make-release.ps1: Inno's SignTool with SignedUninstaller=yes, the MSI after wix build).
#
# -Publish creates a GitHub release (tag v<version>, gh CLI signed in) with the zip, SHA256SUMS.txt and version.json.
# Commit and push first: the tag goes on the latest commit of main. Release notes are English.
# Version, version.json, SHA256SUMS and the resolved issues come from mvrCommon's tools\Release.psm1.

param(
  [switch]$NoBuild,
  [switch]$Publish,
  [string]$Notes = ''
)

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
Import-Module (Join-Path $root '3thParty\mvrCommon\tools\Release.psm1') -Force
$repo = 'mvanrijnen/MyApp'
$release = Join-Path $root 'Win64\Release'
$dist = Join-Path $release 'dist'
$exe = Join-Path $release 'MyApp.exe'

if (-not $NoBuild) {
  & cmd /c "`"$root\build.cmd`" Release"
  if ($LASTEXITCODE -ne 0) { throw "Build failed ($LASTEXITCODE)" }
}
$version = Get-ExeVersion -Path $exe

# Sign the exe before it is packed; an exe that already has a valid signature is kept.
$sign = Join-Path $root '3thParty\mvrCommon\tools\sign-certumcloud.ps1'
# A hashtable: the elements of an array would be passed by position, as file names.
$signArgs = @{ Description = 'MyApp'; Url = "https://github.com/$repo" }
$signing = (& $sign -IsConfigured) -eq 'yes'
if ($signing -and (Get-AuthenticodeSignature $exe).Status -ne 'Valid') { & $sign @signArgs $exe }
$signed = (Get-AuthenticodeSignature $exe).Status -eq 'Valid'
if ($Publish -and $signing -and -not $signed) { throw 'Signing is configured but the exe has no valid signature.' }

Remove-Item $dist -Recurse -Force -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force $dist | Out-Null
$zip = Join-Path $dist "MyApp-$version-win64-portable.zip"
Compress-Archive -Path $exe, (Join-Path $root 'LICENSE') -DestinationPath $zip -CompressionLevel Optimal

$files = @($zip)
$sums = Write-Sha256Sums -Files $files -OutputDir $dist
$sumsFile = Join-Path $dist 'SHA256SUMS.txt'
$versionJson = New-VersionJson -Repo $repo -Version $version -OutputDir $dist

Write-Output "Version: $version"
Write-Output "Signed:  exe $((Get-AuthenticodeSignature $exe).Status)"
$files + $versionJson | ForEach-Object { Write-Output "File:    $_" }
$sums | ForEach-Object { Write-Output "SHA-256: $_" }

if ($Publish) {
  $tag = "v$version"
  $fixed = Get-ResolvedIssuesMarkdown -Repo $repo
  $signedNote = if ($signed) { 'The exe is signed (Authenticode).' } else { '' }
  $text = @"
$Notes

$fixed

## Downloads

| File | What |
|---|---|
| ``MyApp-$version-win64-portable.zip`` | Portable: unzip and run ``MyApp.exe``. |

Windows 10/11, 64-bit. $signedNote

## SHA-256

``````
$($sums -join "`n")
``````
"@
  $notesFile = Join-Path $dist 'release-notes.md'
  [IO.File]::WriteAllText($notesFile, $text.Trim(), (New-Object Text.UTF8Encoding($false)))
  & gh release create $tag $zip $sumsFile $versionJson --repo $repo --title "MyApp $version" --notes-file $notesFile
  if ($LASTEXITCODE -ne 0) { throw "gh release create failed ($LASTEXITCODE)" }
  Write-Output "Release: https://github.com/$repo/releases/tag/$tag"
}
