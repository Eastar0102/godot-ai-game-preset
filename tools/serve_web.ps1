# Serves builds\web on http://localhost:8060 so the web build can be tried in a browser before uploading.
# (Browsers refuse to run Godot web builds from file://.) Ctrl+C to stop.
param([int]$Port = 8060)
$root = Split-Path $PSScriptRoot -Parent
$web = Join-Path $root "builds\web"
if (-not (Test-Path "$web\index.html")) { Write-Host "no web build: run tools\build.ps1 -Target web"; exit 1 }
Write-Host "open http://localhost:$Port/"
& python -I -m http.server $Port --bind 127.0.0.1 --directory $web
