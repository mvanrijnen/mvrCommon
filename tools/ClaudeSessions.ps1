<#
    ClaudeSessions.ps1

    Opens one Claude Code session per project, each in its own Windows Terminal tab.

    1. Updates Claude Code first (claude update).
    2. Opens Windows Terminal with one tab per session below. Every tab starts in the session's folder, gets the
       session name as its title and starts Claude. When you quit Claude, the shell stays open in that folder.

    Copy this script somewhere outside the repositories (it is personal: your folders) and edit the SESSIONS block.
    Run it with:  powershell -ExecutionPolicy Bypass -File ClaudeSessions.ps1

    Fields per session:
      Name    : tab title (required)
      Folder  : start folder (required)
      Profile : name of a Windows Terminal profile for colours/font, e.g. 'PowerShell' (optional)
      Color   : tab colour as hex, e.g. '#1E90FF' (optional)
      Command : what the tab starts; default 'claude' (optional), e.g. 'claude --continue' or 'claude --resume'.
                A ';' in the command must be written as '\;', or wt takes it as the start of a new tab.

    Origin: the author's own session launcher, anonymised for mvrCommon.
#>

# ============================================================================
#  SESSIONS - edit here
# ============================================================================
$Sessions = @(
    @{ Name = 'ProjectA';   Folder = 'C:\Projects\ProjectA' }
    @{ Name = 'ProjectB';   Folder = 'C:\Projects\ProjectB';   Color = '#1E90FF' }
    @{ Name = 'ProjectC';   Folder = 'C:\Projects\ProjectC';   Profile = 'PowerShell' }
    @{ Name = 'mvrCommon';  Folder = 'C:\Projects\mvrCommon' }
    # @{ Name = 'Example';  Folder = 'C:\Projects\Example';    Command = 'claude --continue' }
)

# Default command for a tab whose session has no Command of its own
$DefaultCommand = 'claude'

# Run 'claude update' before the tabs are opened
$UpdateFirst = $true

# Window: 'new' = always a new window, '0' = add the tabs to the most recently used window
$Window = 'new'

# ============================================================================
#  Nothing to edit below this line
# ============================================================================

if (-not (Get-Command wt.exe -ErrorAction SilentlyContinue)) {
    Write-Error 'Windows Terminal (wt.exe) not found.'
    exit 1
}
if (-not (Get-Command claude -ErrorAction SilentlyContinue)) {
    Write-Error 'Claude Code (claude) not found on the PATH.'
    exit 1
}

# Shell that runs claude in every tab: PowerShell 7 when present, otherwise Windows PowerShell
$Shell = if (Get-Command pwsh.exe -ErrorAction SilentlyContinue) { 'pwsh.exe' } else { 'powershell.exe' }

# --- Step 1: update Claude Code ----------------------------------------------
if ($UpdateFirst) {
    Write-Host 'Updating Claude Code...' -ForegroundColor Cyan
    & claude update
    if ($LASTEXITCODE -ne 0) {
        Write-Warning "claude update ended with exit code $LASTEXITCODE - opening the sessions anyway."
    }
}

# --- Step 2: build the tabs --------------------------------------------------
function Format-WtPath([string]$Path) {
    # A trailing backslash before a quote escapes that quote, so strip it.
    # A root such as 'C:\' becomes 'C:\.' so it does not turn into a drive-relative path.
    $Path = $Path.TrimEnd('\')
    if ($Path -match '^[A-Za-z]:$') { $Path += '\.' }
    return '"' + $Path + '"'
}

$Tabs = foreach ($Session in $Sessions) {
    if (-not $Session.Name -or -not $Session.Folder) {
        Write-Warning 'Session without Name or Folder skipped.'
        continue
    }
    if (-not (Test-Path -LiteralPath $Session.Folder -PathType Container)) {
        Write-Warning "Folder does not exist, session '$($Session.Name)' skipped: $($Session.Folder)"
        continue
    }

    $Command = if ($Session.Command) { $Session.Command } else { $DefaultCommand }

    $Part = @('new-tab')
    if ($Session.Profile) { $Part += '-p "' + $Session.Profile + '"' }
    $Part += '-d ' + (Format-WtPath $Session.Folder)
    $Part += '--title "' + $Session.Name + '"'
    $Part += '--suppressApplicationTitle'   # keeps the shell/claude from overwriting the tab title
    if ($Session.Color) { $Part += '--tabColor "' + $Session.Color + '"' }
    $Part += "$Shell -NoLogo -NoExit -Command $Command"

    $Part -join ' '
}

if (-not $Tabs) {
    Write-Warning 'No valid sessions to open.'
    exit 0
}

# --- Step 3: start Windows Terminal ------------------------------------------
$Arguments = "-w $Window " + ($Tabs -join ' ; ')
Write-Verbose "wt.exe $Arguments"
Start-Process -FilePath 'wt.exe' -ArgumentList $Arguments
