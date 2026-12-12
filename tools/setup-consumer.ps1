# Connects a project to mvrCommon. Safe to run again: every step checks first and only adds what is missing.
#
#   powershell -File <mvrCommon>\tools\setup-consumer.ps1 -ProjectDir W:\MyProject [-NoSubmodule]
#
# 1. git submodule add -b stable https://github.com/mvanrijnen/mvrCommon.git 3thParty/mvrCommon
#    (skipped with -NoSubmodule, or when it exists).
# 2. .claude\skills\mvrcommon\SKILL.md from templates\claude\skills\mvrcommon (overwritten: the template is the
#    source; local changes belong in mvrCommon).
# 3. The "mvrCommon" section of templates\CLAUDE.consumer.md in the project's CLAUDE.md (between the
#    mvrCommon:begin/end markers; replaced when present, appended when not).
#
# It stages nothing and commits nothing: review with git status/diff, then commit in the project (its own rules).

param(
  [Parameter(Mandatory = $true)][string]$ProjectDir,
  [switch]$NoSubmodule
)

$ErrorActionPreference = 'Stop'
$common = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$project = (Resolve-Path $ProjectDir).Path
$remote = 'https://github.com/mvanrijnen/mvrCommon.git'
$subPath = '3thParty/mvrCommon'

if (-not (Test-Path (Join-Path $project '.git'))) { throw "$project is not the root of a git repository." }

# 1. Submodule.
if (-not $NoSubmodule) {
  if (Test-Path (Join-Path $project "$subPath\.git")) {
    Write-Output "submodule: present"
  }
  else {
    & git -C $project submodule add -b stable $remote $subPath
    if ($LASTEXITCODE -ne 0) { throw "git submodule add failed ($LASTEXITCODE)" }
    Write-Output "submodule: added ($subPath, branch stable)"
  }
}

# 2. Skill.
$skillDir = Join-Path $project '.claude\skills\mvrcommon'
New-Item -ItemType Directory -Force $skillDir | Out-Null
Copy-Item (Join-Path $common 'templates\claude\skills\mvrcommon\SKILL.md') (Join-Path $skillDir 'SKILL.md') -Force
Write-Output "skill: .claude\skills\mvrcommon\SKILL.md"

# 3. CLAUDE.md section.
$claude = Join-Path $project 'CLAUDE.md'
$snippet = (Get-Content (Join-Path $common 'templates\CLAUDE.consumer.md') -Raw).TrimEnd() + "`n"
$text = if (Test-Path $claude) { Get-Content $claude -Raw } else { '' }
$pattern = '(?s)## mvrCommon \(shared code\)\r?\n\r?\n<!-- mvrCommon:begin.*?<!-- mvrCommon:end -->\r?\n?'
if ($text -match $pattern) {
  $text = [regex]::Replace($text, $pattern, { param($m) $snippet })
  Write-Output "CLAUDE.md: section replaced"
}
else {
  $text = $text.TrimEnd() + "`n`n" + $snippet
  Write-Output "CLAUDE.md: section appended"
}
[IO.File]::WriteAllText($claude, $text, (New-Object Text.UTF8Encoding($false)))

Write-Output "Done. Review with: git -C `"$project`" status"
