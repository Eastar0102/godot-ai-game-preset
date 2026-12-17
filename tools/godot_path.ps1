# Prints the path of the Godot 4 executable. -Console returns the console build (for headless/CLI use).
param([switch]$Console)

$pattern = if ($Console) { 'Godot_v4*_win64_console.exe' } else { 'Godot_v4*_win64.exe' }
$roots = @("$env:LOCALAPPDATA\Microsoft\WinGet\Packages", "$env:ProgramFiles\Godot", "$env:USERPROFILE\Godot")
foreach ($r in $roots) {
    if (-not (Test-Path $r)) { continue }
    $hit = Get-ChildItem $r -Recurse -Filter $pattern -ErrorAction SilentlyContinue |
        Sort-Object Name -Descending | Select-Object -First 1
    if ($hit) { return $hit.FullName }
}
throw "Godot 4 not found. Install with: winget install GodotEngine.GodotEngine"
