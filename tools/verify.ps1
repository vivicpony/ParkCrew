$ErrorActionPreference = 'Stop'

$Godot = 'D:\Projects\Godot\Godot_v4.6.3-stable_win64.exe\Godot_v4.6.3-stable_win64_console.exe'
$Project = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path

if (-not (Test-Path -LiteralPath $Godot -PathType Leaf)) {
    throw "Godot CLI was not found at $Godot"
}

Write-Host "Godot: $(& $Godot --version)"
Write-Host 'Importing and validating project...'
& $Godot --headless --path $Project --editor --quit
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host 'Running headless tests...'
& $Godot --headless --path $Project --script 'res://tests/run_all.gd'
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host 'Running spatial interaction foundation tests...'
& $Godot --headless --path $Project --script 'res://gameplay/interactions/spatial/tests/run_spatial_interaction_tests.gd'
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host 'Running yaw-only character orientation tests...'
& $Godot --headless --path $Project --script 'res://core/world/tests/run_yaw_only_orientation_tests.gd'
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host 'Running Carousel Incident 3.0 contract tests...'
& $Godot --headless --path $Project --script 'res://gameplay/rides/carousel/tests/run_carousel_gate1_tests.gd'
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host 'Running isolated Interaction Lab deterministic tests...'
& $Godot --headless --path $Project --script 'res://interaction_lab/tests/run_interaction_lab_tests.gd'
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host 'Running service, power, and construction-prop integration tests...'
& $Godot --headless --path $Project --script 'res://tests/service_power_test.gd'
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host 'Running complete semantic save integration test...'
& $Godot --headless --path $Project --script 'res://tests/save_integration_test.gd'
exit $LASTEXITCODE
