# Connects a project to mvrCommon. Safe to run again: every step checks first and only adds what is missing.
#
#   powershell -File <mvrCommon>\tools\setup-consumer.ps1 -ProjectDir W:\MyProject [-SubPath backend/3thParty/mvrCommon] [-NoSubmodule]
#
# 1. git submodule add -b stable https://github.com/mvanrijnen/mvrCommon.git 3thParty/mvrCommon
#    (skipped with -NoSubmodule, or when it exists). -SubPath puts it elsewhere (a project whose Delphi code lives
#    in a subfolder, like IPTVGateway's backend\); the skill and the CLAUDE.md section then name that path.
# 2. Every skill in templates\claude\skills (mvrcommon, signed-release) to .claude\skills\<name>\SKILL.md (overwritten: the template is the
#    source; local changes belong in mvrCommon).
# 3. The "mvrCommon" section of templates\CLAUDE.consumer.md in the project's CLAUDE.md (between the
#    mvrCommon:begin/end markers; replaced when present, appended when not).
#
# It stages nothing and commits nothing: review with git status/diff, then commit in the project (its own rules).

param(
  [Parameter(Mandatory = $true)][string]$ProjectDir,
  [string]$SubPath = '3thParty/mvrCommon',
  [switch]$NoSubmodule
)

$ErrorActionPreference = 'Stop'
$common = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$project = (Resolve-Path $ProjectDir).Path
$remote = 'https://github.com/mvanrijnen/mvrCommon.git'

if (-not (Test-Path (Join-Path $project '.git'))) { throw "$project is not the root of a git repository." }

# 1. Submodule.
if (-not $NoSubmodule) {
  if (Test-Path (Join-Path $project "$SubPath\.git")) {
    Write-Output "submodule: present"
  }
  else {
    & git -C $project submodule add -b stable $remote $SubPath
    if ($LASTEXITCODE -ne 0) { throw "git submodule add failed ($LASTEXITCODE)" }
    Write-Output "submodule: added ($SubPath, branch stable)"
  }
}

# 2. Skill.
$winSub = $SubPath.Replace('/', '\')
function Set-SubPath([string]$Text) {
  # The templates name the default path; a project with another -SubPath gets its own path in both notations.
  return $Text.Replace('3thParty\mvrCommon', $winSub).Replace('3thParty/mvrCommon', $SubPath)
}
foreach ($template in Get-ChildItem (Join-Path $common 'templates\claude\skills') -Directory) {
  $skillDir = Join-Path $project ".claude\skills\$($template.Name)"
  New-Item -ItemType Directory -Force $skillDir | Out-Null
  $skill = Set-SubPath (Get-Content (Join-Path $template.FullName 'SKILL.md') -Raw -Encoding UTF8)
  [IO.File]::WriteAllText((Join-Path $skillDir 'SKILL.md'), $skill, (New-Object Text.UTF8Encoding($false)))
  Write-Output "skill: .claude\skills\$($template.Name)\SKILL.md"
}

# 3. CLAUDE.md section.
$claude = Join-Path $project 'CLAUDE.md'
$snippet = (Set-SubPath (Get-Content (Join-Path $common 'templates\CLAUDE.consumer.md') -Raw -Encoding UTF8)).TrimEnd() + "`n"
$text = if (Test-Path $claude) { Get-Content $claude -Raw -Encoding UTF8 } else { '' }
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
