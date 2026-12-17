# Runs the game for N frames (opens a window briefly), saves a screenshot, and quits.
# Examples:
#   tools\shot.ps1 -Level 3 -Moves DDR -Out shots\l3.png
#   tools\shot.ps1 -Screen title -Lang en
#   tools\shot.ps1 -Screen story:0 -Line 3          (chapter 1 intro, 4th line, fully typed)
param(
    [string]$Out = "shots\latest.png",
    [int]$Frames = 60,
    [int]$Level = 0,
    [string]$Moves = "",
    [string]$Screen = "",
    [int]$Line = -1,
    [string]$Lang = "",
    [string]$Hold = "",
    [string]$Press = "",
    [switch]$Debug
)
$ErrorActionPreference = 'Continue'
$root = Split-Path $PSScriptRoot -Parent
$godot = & "$PSScriptRoot\godot_path.ps1" -Console
$outPath = if ([IO.Path]::IsPathRooted($Out)) { $Out } else { Join-Path $root $Out }

$userArgs = @("--screenshot=$($outPath -replace '\\','/')", "--frames=$Frames")
if ($Level -gt 0) { $userArgs += "--level=$Level" }
if ($Moves) { $userArgs += "--moves=$Moves" }
if ($Screen) { $userArgs += "--screen=$Screen" }
if ($Line -ge 0) { $userArgs += "--line=$Line" }
if ($Lang) { $userArgs += "--lang=$Lang" }
if ($Hold) { $userArgs += "--hold=$Hold" }
if ($Press) { $userArgs += "--press=$Press" }
if (-not $Debug) { $userArgs += "--hide-debug" }

& $godot --headless --path $root --import 2>&1 | Out-Null  # pick up changed assets first
& $godot --path $root -- @userArgs 2>&1 | ForEach-Object { "$_" } | Where-Object { $_ -match 'DevTools|ERROR' }
if (Test-Path $outPath) { Write-Host "saved: $outPath" } else { Write-Host "screenshot failed"; exit 1 }
