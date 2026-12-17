# Opens the project in the Godot editor (does not block).
$root = Split-Path $PSScriptRoot -Parent
$godot = & "$PSScriptRoot\godot_path.ps1"
Start-Process -FilePath $godot -ArgumentList '-e', '--path', "`"$root`""
