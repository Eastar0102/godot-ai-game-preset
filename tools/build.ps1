# Builds release versions of the game into builds/.
#   tools\build.ps1                 Windows + Web (runs tests first)
#   tools\build.ps1 -Target windows
#   tools\build.ps1 -SkipTests
# Output (names come from project.godot config/name and export_presets.cfg export_path):
#   builds\windows\<Game>.exe                 + <Game>.pck (separate pck so butler can send small patches)
#   builds\web\index.html (+ .js .wasm .pck)  (no threads -> works on itch.io without special headers)
#   builds\<Game>-<version>-windows.zip / -web.zip
# Before exporting: unit tests + headless playtest. After: the exported exe takes a screenshot
# (builds\check-windows.png) and plays the whole game once (builds\playtest-windows.json).
param(
    [ValidateSet("all", "windows", "web")] [string]$Target = "all",
    [switch]$SkipTests
)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$godot = & "$PSScriptRoot\godot_path.ps1" -Console
Set-Location $root

$godotVersion = (& $godot --version 2>$null | Select-Object -First 1).Trim()       # e.g. 4.7.2.stable.official.xxxx
$tplVersion = ($godotVersion -split '\.')[0..3] -join '.'                           # 4.7.2.stable
$tplDir = Join-Path $env:APPDATA "Godot\export_templates\$tplVersion"
$need = @{ windows = "windows_release_x86_64.exe"; web = "web_nothreads_release.zip" }
$targets = if ($Target -eq "all") { @("windows", "web") } else { @($Target) }
foreach ($t in $targets) {
    if (-not (Test-Path (Join-Path $tplDir $need[$t]))) {
        Write-Host "export template missing: $tplDir\$($need[$t])"
        Write-Host "install it with: tools\install_templates.ps1"
        exit 1
    }
}

$version = ((Select-String -Path project.godot -Pattern '^config/version="(.+)"').Matches[0].Groups[1].Value)
$gameName = ((Select-String -Path project.godot -Pattern '^config/name="(.+)"').Matches[0].Groups[1].Value)
$exePaths = @((Select-String -Path export_presets.cfg -Pattern '^export_path="(.+\.exe)"').Matches | ForEach-Object { $_.Groups[1].Value })
$winOut = if ($exePaths.Count -gt 0) { $exePaths[0] -replace '/', '\' } else { "builds\windows\game.exe" }
$base = [IO.Path]::GetFileNameWithoutExtension($winOut)
Write-Host "== $gameName v$version (Godot $godotVersion) =="

if (-not $SkipTests) {
    & powershell -ExecutionPolicy Bypass -File "$PSScriptRoot\test.ps1"
    if ($LASTEXITCODE -ne 0) { Write-Host "tests failed; not building"; exit 1 }
    Write-Host "== playtest (headless) =="
    & powershell -ExecutionPolicy Bypass -File "$PSScriptRoot\playtest.ps1" | Select-Object -Last 1
    if ($LASTEXITCODE -ne 0) { Write-Host "playtest failed (shots\playtest.json); not building"; exit 1 }
}

$presets = @{ windows = "Windows"; web = "Web" }
$outs = @{ windows = $winOut; web = "builds\web\index.html" }
$ok = $true
foreach ($t in $targets) {
    $dir = Split-Path $outs[$t] -Parent
    if (Test-Path $dir) { Get-ChildItem $dir | Remove-Item -Recurse -Force }  # keep the folder: a local web server may be serving it
    New-Item -ItemType Directory -Force $dir | Out-Null
    Write-Host "== export $t =="
    $log = & $godot --headless --path $root --export-release $presets[$t] $outs[$t] 2>&1 | ForEach-Object { "$_" }
    $log | Where-Object { $_ -match 'ERROR|error' } | ForEach-Object { Write-Host "  $_" }
    if (-not (Test-Path $outs[$t])) { Write-Host "  export failed"; $ok = $false; continue }
    $zip = "builds\$base-$version-$t.zip"
    if (Test-Path $zip) { Remove-Item $zip }
    Compress-Archive -Path "$dir\*" -DestinationPath $zip
    $mb = [math]::Round(((Get-ChildItem $dir -Recurse | Measure-Object Length -Sum).Sum / 1MB), 1)
    Write-Host "  ok: $($outs[$t])  ($mb MB)  -> $zip"
}

# Smoke check: run the exported exe, take a screenshot of the title, quit.
if ($ok -and $targets -contains "windows") {
    $shot = Join-Path $root "builds\check-windows.png"
    if (Test-Path $shot) { Remove-Item $shot }
    $p = Start-Process -FilePath (Join-Path $root $outs.windows) -ArgumentList "--", "--screenshot=$($shot -replace '\\','/')", "--frames=90" -PassThru -Wait
    if (Test-Path $shot) { Write-Host "  exe runs: $shot" } else { Write-Host "  exe did not produce a screenshot (exit $($p.ExitCode))"; $ok = $false }
    # Release builds have no safety checks: play the whole game once with the exported exe.
    & powershell -ExecutionPolicy Bypass -File "$PSScriptRoot\playtest.ps1" -Exe $outs.windows -Out "builds\playtest-windows.json" | Select-Object -Last 1 | ForEach-Object { Write-Host "  exe $_" }
    if ($LASTEXITCODE -ne 0) { Write-Host "  exe playtest failed (builds\playtest-windows.json)"; $ok = $false }
}

if ($ok) { Write-Host "BUILD: PASS" } else { Write-Host "BUILD: FAIL"; exit 1 }
