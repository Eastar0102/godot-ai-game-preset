# Automated play-test: launches the real game and plays it from the title to the ending with real
# input actions (solver solutions), checking undo/restart/pause, every level, errors and frame times.
#   tools\playtest.ps1            headless (fast, logic + flow)
#   tools\playtest.ps1 -Window    real window + GPU (frame times are meaningful)
#   tools\playtest.ps1 -Exe builds\windows\MyGame.exe   test an exported build
# Report: shots\playtest.json   Exit code 0 = AUTOPLAY: PASS
param(
    [switch]$Window,
    [string]$Exe = "",
    [string]$Out = "shots\playtest.json"
)
$ErrorActionPreference = 'Continue'
$root = Split-Path $PSScriptRoot -Parent
$outPath = if ([IO.Path]::IsPathRooted($Out)) { $Out } else { Join-Path $root $Out }
if (Test-Path $outPath) { Remove-Item $outPath }
$userArgs = @("--autoplay=$($outPath -replace '\\','/')", "--hide-debug")

if ($Exe) {
    $exePath = if ([IO.Path]::IsPathRooted($Exe)) { $Exe } else { Join-Path $root $Exe }
    $log = Join-Path $env:TEMP "playtest_exe.txt"
    $p = Start-Process -FilePath $exePath -ArgumentList (@("--") + $userArgs) -PassThru -Wait -RedirectStandardOutput $log
    Get-Content $log | Where-Object { $_ -match '^(ok|FAIL)|AUTOPLAY' }
    $code = $p.ExitCode
} else {
    $godot = & "$PSScriptRoot\godot_path.ps1" -Console
    & $godot --headless --path $root --import 2>&1 | Out-Null
    $engineArgs = @("--path", $root)
    if (-not $Window) { $engineArgs = @("--headless") + $engineArgs }
    & $godot @engineArgs -- @userArgs 2>&1 | ForEach-Object { "$_" } | Where-Object { $_ -match '^(ok|FAIL)|AUTOPLAY|ERROR|SCRIPT ERROR' }
    $code = $LASTEXITCODE
}
if (-not (Test-Path $outPath)) { Write-Host "no report written (crash?) exit=$code"; exit 1 }
exit $code
