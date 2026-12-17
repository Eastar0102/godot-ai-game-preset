# Launches the game in its own window (does not block).
$root = Split-Path $PSScriptRoot -Parent
$godot = & "$PSScriptRoot\godot_path.ps1"
Start-Process -FilePath $godot -ArgumentList '--path', "`"$root`""
