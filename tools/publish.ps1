# Uploads builds/ to itch.io with butler (itch.io's official uploader). Run tools\build.ps1 first.
# One-time setup:
#   1. Make an itch.io account and create a project page (Kind of project: HTML for the web build).
#      Leave its visibility as Draft/Restricted while testing — only people with the link (and you) can see it.
#   2. Put the page id in tools\publish.json:  { "itch": "<itch-username>/<project-url-name>" }
#   3. tools\publish.ps1 -InstallButler        (downloads butler into tools\bin, not tracked by git)
#   4. tools\bin\butler.exe login              (opens the browser; you sign in yourself)
# Then every release:
#   tools\build.ps1; tools\publish.ps1          (both channels)   or   tools\publish.ps1 -Channel web
param(
    [ValidateSet("all", "windows", "web")] [string]$Channel = "all",
    [switch]$InstallButler,
    [switch]$DryRun
)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
Set-Location $root
$butler = Join-Path $PSScriptRoot "bin\butler.exe"

if ($InstallButler) {
    $tmp = Join-Path $env:TEMP "butler.zip"
    & curl.exe -L --fail -o $tmp "https://broth.itch.zone/butler/windows-amd64/LATEST/archive/default"
    if ($LASTEXITCODE -ne 0) { throw "butler download failed" }
    Expand-Archive -Force $tmp (Split-Path $butler -Parent)
    Remove-Item $tmp
    & $butler -V
    Write-Host "next: tools\bin\butler.exe login"
    exit 0
}

$cfg = Get-Content "$PSScriptRoot\publish.json" -Raw | ConvertFrom-Json
if (-not $cfg.itch -or $cfg.itch -like "*<*") { Write-Host "set your itch.io page in tools\publish.json first"; exit 1 }
if (-not (Test-Path $butler)) {
    $cmd = Get-Command butler -ErrorAction SilentlyContinue
    if ($cmd) { $butler = $cmd.Source } else { Write-Host "butler not found: run tools\publish.ps1 -InstallButler"; exit 1 }
}
$version = ((Select-String -Path project.godot -Pattern '^config/version="(.+)"').Matches[0].Groups[1].Value)
$dirs = @{ windows = "builds\windows"; web = "builds\web" }
$channels = if ($Channel -eq "all") { @("windows", "web") } else { @($Channel) }
foreach ($c in $channels) {
    if (-not (Test-Path $dirs[$c])) { Write-Host "missing $($dirs[$c]); run tools\build.ps1"; exit 1 }
    $bargs = @("push", $dirs[$c], "$($cfg.itch):$c", "--userversion", $version)
    if ($DryRun) { $bargs += "--dry-run" }
    Write-Host "== butler $($bargs -join ' ')"
    & $butler @bargs
    if ($LASTEXITCODE -ne 0) { Write-Host "PUBLISH: FAIL ($c)"; exit 1 }
}
Write-Host "PUBLISH: PASS  -> https://$(($cfg.itch -split '/')[0]).itch.io/$(($cfg.itch -split '/')[1])"
