$ErrorActionPreference = 'Stop'

$Godot = 'D:\Projects\Godot\Godot_v4.6.3-stable_win64.exe\Godot_v4.6.3-stable_win64.exe'
$Project = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path

if (-not (Test-Path -LiteralPath $Godot -PathType Leaf)) {
    throw "Godot was not found at $Godot"
}

& $Godot --path $Project --scene 'res://interaction_lab/interaction_lab.tscn'
exit $LASTEXITCODE
