# Downloads the official Godot export templates for the installed Godot version (GitHub release, ~1.3 GB)
# and installs only the files builds need (Windows + Web, ~150 MB) into %APPDATA%\Godot\export_templates\<ver>.
#   tools\install_templates.ps1            Windows + Web
#   tools\install_templates.ps1 -All       keep every platform (Linux, macOS, Android, ...)
param([switch]$All)
$ErrorActionPreference = 'Stop'
$godot = & "$PSScriptRoot\godot_path.ps1" -Console
$full = (& $godot --version 2>$null | Select-Object -First 1).Trim()   # 4.7.2.stable.official.xxxx
$parts = $full -split '\.'
$tplVersion = $parts[0..3] -join '.'                                    # 4.7.2.stable
$tag = ($parts[0..2] -join '.') + "-" + $parts[3]                        # 4.7.2-stable
$dest = Join-Path $env:APPDATA "Godot\export_templates\$tplVersion"
$url = "https://github.com/godotengine/godot/releases/download/$tag/Godot_v$tag`_export_templates.tpz"
$tmp = Join-Path $env:TEMP "godot_templates_$tag.tpz"

if (-not (Test-Path $tmp)) {
    Write-Host "downloading $url"
    & curl.exe -L --fail -o $tmp $url
    if ($LASTEXITCODE -ne 0) { Remove-Item $tmp -ErrorAction SilentlyContinue; throw "download failed" }
}

$keep = @("version.txt", "windows_release_x86_64.exe", "windows_debug_x86_64.exe",
          "web_nothreads_release.zip", "web_nothreads_debug.zip", "web_release.zip", "web_debug.zip")
Add-Type -AssemblyName System.IO.Compression.FileSystem
New-Item -ItemType Directory -Force $dest | Out-Null
$zip = [IO.Compression.ZipFile]::OpenRead($tmp)
try {
    foreach ($e in $zip.Entries) {
        if (-not $e.Name) { continue }
        if ($All -or $keep -contains $e.Name) {
            [IO.Compression.ZipFileExtensions]::ExtractToFile($e, (Join-Path $dest $e.Name), $true)
            Write-Host "  $($e.Name)"
        }
    }
} finally { $zip.Dispose() }
Remove-Item $tmp
Write-Host "installed to $dest"
