# Runs unit tests + a headless smoke run. Exit code 0 = everything passed.
$ErrorActionPreference = 'Continue'
$root = Split-Path $PSScriptRoot -Parent
$godot = & "$PSScriptRoot\godot_path.ps1" -Console

# Re-import changed assets (fast when nothing changed; running the game alone does not re-import).
& $godot --headless --path $root --import 2>&1 | Out-Null

Write-Host "== unit tests =="
& $godot --headless --path $root -s res://tools/run_tests.gd 2>&1 | ForEach-Object { "$_" } |
    Where-Object { $_ -notmatch '^Godot Engine v' -and $_ -ne '' }
$unit = $LASTEXITCODE

Write-Host "== smoke run (120 frames, headless) =="
$out = & $godot --headless --path $root -- --quit-after=120 2>&1 | ForEach-Object { "$_" }
$errs = $out | Where-Object { $_ -match 'ERROR' }
if ($errs) { $errs; $smoke = 1 } else { Write-Host "smoke ok"; $smoke = 0 }

if ($unit -ne 0 -or $smoke -ne 0) { Write-Host "RESULT: FAIL"; exit 1 }
Write-Host "RESULT: PASS"
exit 0
