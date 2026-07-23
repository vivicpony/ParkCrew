$ErrorActionPreference = 'Stop'

$Godot = 'D:\Projects\Godot\Godot_v4.6.3-stable_win64.exe\Godot_v4.6.3-stable_win64_console.exe'
$Project = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path

if (-not (Test-Path -LiteralPath $Godot -PathType Leaf)) {
    throw "Godot CLI was not found at $Godot"
}

& $Godot --headless --path $Project --editor --quit
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

& $Godot --headless --path $Project --script 'res://interaction_lab/tests/run_interaction_lab_tests.gd'
exit $LASTEXITCODE
