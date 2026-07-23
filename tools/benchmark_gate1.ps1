$ErrorActionPreference = 'Stop'

$Godot = 'D:\Projects\Godot\Godot_v4.6.3-stable_win64.exe\Godot_v4.6.3-stable_win64_console.exe'
$Project = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$OutputDirectory = Join-Path $Project '.local\benchmark'
$Stamp = Get-Date -Format 'yyyyMMdd-HHmmss-fff'
$BenchmarkLog = Join-Path $OutputDirectory "gate1-$Stamp.log"
$DurationSeconds = 12
if ($args.Count -gt 0) {
    $DurationSeconds = [Math]::Max([double]$args[0], 3)
}

$PreviousErrorActionPreference = $ErrorActionPreference
$ErrorActionPreference = 'Continue'
$BenchmarkOutput = @(& $Godot `
    --path $Project `
    --windowed `
    --resolution 1920x1080 `
    --rendering-method gl_compatibility `
    --rendering-driver opengl3 `
    --script res://tools/benchmark_gate1.gd `
    -- "--duration=$DurationSeconds" 2>&1)
$BenchmarkExitCode = $LASTEXITCODE
$ErrorActionPreference = $PreviousErrorActionPreference
$BenchmarkOutput | ForEach-Object { Write-Host $_ }
$BenchmarkText = $BenchmarkOutput -join [Environment]::NewLine
New-Item -ItemType Directory -Force -Path $OutputDirectory | Out-Null
Set-Content -LiteralPath $BenchmarkLog -Value $BenchmarkText -Encoding UTF8

if ($BenchmarkExitCode -ne 0) {
    throw "Gate 1 benchmark missed the GDD frame-time target (exit $BenchmarkExitCode)."
}
if (
    $BenchmarkText -notmatch 'GATE1_ENV display=windows rendering_method=gl_compatibility rendering_driver=opengl3 .*visible_window=true.*render_size=1920x1080.*physical_window_size=1920x1080.*quality_profile=medium_compatibility_native_1080p.*render_scale=1\.00.*msaa_3d=2x.*screen_space_aa=disabled.*anisotropy=4x.*shadow_atlas=2048'
) {
    throw 'Gate 1 benchmark did not prove the visible 1920x1080 Medium quality baseline.'
}
if ($BenchmarkText -notmatch 'GATE1_LOAD phase=Peak guests_active=80 guests_configured=80 rain=LIGHT_RAIN rain_particles=1800 carousel=running_moving pirate_ship=running_moving') {
    throw 'Gate 1 benchmark did not prove the required Peak/rain render load.'
}
if ($BenchmarkText -notmatch 'GATE1_RESULT status=PASS .*frame_budget_msec=16\.67 .*target_percent=90\.00') {
    throw 'Gate 1 benchmark did not prove the 16.67 ms / 90% frame-time target.'
}
Write-Host "Benchmark log: $BenchmarkLog"
