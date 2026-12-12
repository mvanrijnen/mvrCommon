# Shared release helpers for the projects' make-release scripts. Import with
#   Import-Module (Join-Path $root '3thParty\mvrCommon\tools\Release.psm1') -Force
#
# Origin: DesktopIconKeeper (tools\make-release.ps1) and RDCManagerX (Tools\make-release-zip.ps1).
#
# Conventions (docs\conventions.md):
# - Every release carries version.json (New-VersionJson): the update check downloads it first and GitHub counts the
#   downloads (= number of update checks). It is not listed in SHA256SUMS.txt.
# - Release notes list the closed (completed) issues that no earlier release lists yet (Get-ResolvedIssuesMarkdown).
# - Everything on GitHub is English.

Set-StrictMode -Version Latest

function Get-ExeVersion {
  <# The FileVersion of an exe; throws when it does not match -Pattern (default: yyyy.mm.dd.xxx). #>
  param(
    [Parameter(Mandatory)][string]$Path,
    [string]$Pattern = '^\d{4}\.\d{2}\.\d{2}\.\d{3,5}$'
  )
  if (-not (Test-Path $Path)) { throw "Not found: $Path" }
  $version = (Get-Item $Path).VersionInfo.FileVersion
  if ($version -notmatch $Pattern) { throw "Unexpected version '$version' in $Path" }
  return $version
}

function ConvertTo-MsiVersion {
  <# yyyy.mm.dd.xxx -> yy.mm.xxx (MSI: major <= 255, minor <= 255, build <= 65535; with the default continuous counter
     xxx never resets, so it always rises). -DailyCounter (version.config.json "counter": "daily", xxx restarts every
     day): yy.mm.(dd*1000+xxx), so the build field still rises within a month; xxx must then be at most 999. #>
  param([Parameter(Mandatory)][string]$Version, [switch]$DailyCounter)
  if ($Version -notmatch '^(\d{4})\.(\d{2})\.(\d{2})\.(\d{3,5})$') { throw "Not a date version: $Version" }
  $build = [int]$Matches[4]
  if ($DailyCounter) {
    if ($build -gt 999) { throw "Daily build number $build does not fit yy.mm.(dd*1000+xxx): $Version" }
    $build = [int]$Matches[3] * 1000 + $build
  }
  return '{0}.{1}.{2}' -f ([int]$Matches[1] - 2000), [int]$Matches[2], $build
}

function New-VersionJson {
  <# Writes version.json in the shape of the GitHub API answer ({"tag_name","html_url"}); returns its path. #>
  param(
    [Parameter(Mandatory)][string]$Repo,       # owner/name
    [Parameter(Mandatory)][string]$Version,
    [Parameter(Mandatory)][string]$OutputDir
  )
  $tag = "v$Version"
  $path = Join-Path $OutputDir 'version.json'
  $json = '{"tag_name":"' + $tag + '","html_url":"https://github.com/' + $Repo + '/releases/tag/' + $tag + '"}'
  [IO.File]::WriteAllText($path, $json, (New-Object Text.UTF8Encoding($false)))
  return $path
}

function Write-Sha256Sums {
  <# Writes SHA256SUMS.txt for -Files into -OutputDir; returns the lines ("<hash>  <name>"). #>
  param(
    [Parameter(Mandatory)][string[]]$Files,
    [Parameter(Mandatory)][string]$OutputDir
  )
  $sums = $Files | ForEach-Object { '{0}  {1}' -f (Get-FileHash -Algorithm SHA256 $_).Hash.ToLower(), (Split-Path -Leaf $_) }
  [IO.File]::WriteAllLines((Join-Path $OutputDir 'SHA256SUMS.txt'), [string[]]$sums)
  return $sums
}

function Get-ResolvedIssuesMarkdown {
  <# "## Resolved issues" with every issue closed as completed that no earlier release body lists ("- #n ").
     By number, not by date: a release may have been updated later with issues closed after its publication. #>
  param([Parameter(Mandatory)][string]$Repo)
  $listed = @{}
  $bodies = (& gh release list --repo $Repo --limit 200 --exclude-drafts --json tagName --jq '.[].tagName') |
    ForEach-Object { & gh release view $_ --repo $Repo --json body --jq '.body' }
  foreach ($match in [regex]::Matches(($bodies -join "`n"), '(?m)^- #(\d+) ')) { $listed[[int]$match.Groups[1].Value] = $true }
  $issues = (& gh issue list --repo $Repo --state closed --limit 500 --search 'reason:completed' --json number,title) | ConvertFrom-Json
  if ($LASTEXITCODE -ne 0) { throw "gh issue list failed ($LASTEXITCODE)" }
  $issues = @($issues | Where-Object { -not $listed.ContainsKey([int]$_.number) })
  if (-not $issues) { return '' }
  return "## Resolved issues`n`n" + (($issues | Sort-Object number | ForEach-Object { "- #$($_.number) $($_.title)" }) -join "`n") + "`n"
}

function Find-Tool {
  <# The first existing candidate path, else the command on the PATH; throws when neither exists. #>
  param([Parameter(Mandatory)][string]$Name, [string[]]$Candidates = @())
  foreach ($c in $Candidates) { if ($c -and (Test-Path $c)) { return $c } }
  $cmd = Get-Command $Name -ErrorAction SilentlyContinue
  if ($cmd) { return $cmd.Source }
  throw "$Name not found"
}

function ConvertTo-LicenseRtf {
  <# A plain RTF of a LICENSE file (for the MSI license page); returns the RTF path. #>
  param([Parameter(Mandatory)][string]$LicenseFile, [Parameter(Mandatory)][string]$OutputFile)
  $body = (Get-Content -Raw $LicenseFile).Replace('\', '\\').Replace('{', '\{').Replace('}', '\}') -replace "`r?`n", "\par`r`n"
  [IO.File]::WriteAllText($OutputFile, "{\rtf1\ansi\deff0{\fonttbl{\f0 Segoe UI;}}\fs18`r`n$body}", [Text.Encoding]::ASCII)
  return $OutputFile
}

Export-ModuleMember -Function Get-ExeVersion, ConvertTo-MsiVersion, New-VersionJson, Write-Sha256Sums, Get-ResolvedIssuesMarkdown, Find-Tool, ConvertTo-LicenseRtf
