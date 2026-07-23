$ErrorActionPreference = 'Stop'

$Godot = 'D:\Projects\Godot\Godot_v4.6.3-stable_win64.exe\Godot_v4.6.3-stable_win64_console.exe'
$Project = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$Port = 27342
$Stamp = Get-Date -Format 'yyyyMMdd-HHmmss-fff'
$RunDirectory = Join-Path $Project ".local\network-resilience\$Stamp"
$AppDataRoot = Join-Path $RunDirectory 'appdata'
$HostLog = Join-Path $RunDirectory 'host.log'
$HostErrorLog = Join-Path $RunDirectory 'host.err.log'
$ClientLog = Join-Path $RunDirectory 'client.log'
$ClientErrorLog = Join-Path $RunDirectory 'client.err.log'
$SaveFile = Join-Path $AppDataRoot 'Godot\app_userdata\PARK CREW\saves\manual_4.json'

New-Item -ItemType Directory -Force -Path $AppDataRoot | Out-Null

$OriginalAppData = $env:APPDATA
$HostProcess = $null
$ClientProcess = $null

try {
    # Keep resilience saves isolated from the owner's real user:// directory.
    $env:APPDATA = $AppDataRoot

    $HostProcess = Start-Process -FilePath $Godot `
        -ArgumentList @(
            '--headless', '--path', $Project, '--quit-after', '900', '--',
            '--server', "--port=$Port", '--network-resilience=host'
        ) `
        -RedirectStandardOutput $HostLog -RedirectStandardError $HostErrorLog `
        -WindowStyle Hidden -PassThru

    Start-Sleep -Milliseconds 700

    $ClientProcess = Start-Process -FilePath $Godot `
        -ArgumentList @(
            '--headless', '--path', $Project, '--quit-after', '900', '--',
            '--client=127.0.0.1', "--port=$Port", '--network-resilience=client'
        ) `
        -RedirectStandardOutput $ClientLog -RedirectStandardError $ClientErrorLog `
        -WindowStyle Hidden -PassThru

    $HostProcess | Wait-Process -Timeout 20
    $ClientProcess | Wait-Process -Timeout 10
    # Wait-Process does not reliably populate ExitCode on the original
    # System.Diagnostics.Process object in Windows PowerShell 5.1. An explicit
    # WaitForExit refreshes the native handle before the assertions below.
    $HostProcess.WaitForExit()
    $ClientProcess.WaitForExit()
    $HostProcess.Refresh()
    $ClientProcess.Refresh()

    if ($HostProcess.ExitCode -ne 0) {
        throw "Resilience host exited with code $($HostProcess.ExitCode). See $HostLog"
    }
    if ($ClientProcess.ExitCode -ne 0) {
        throw "Resilience client exited with code $($ClientProcess.ExitCode). See $ClientLog"
    }

    $HostText = Get-Content -Raw -LiteralPath $HostLog
    $ClientText = Get-Content -Raw -LiteralPath $ClientLog
    $HostErrors = Get-Content -Raw -LiteralPath $HostErrorLog
    $ClientErrors = Get-Content -Raw -LiteralPath $ClientErrorLog

    $HostPattern = 'NETWORK_RESILIENCE host joins=(?<joins>\d+) leaves=(?<leaves>\d+) first_peer=(?<firstPeer>\d+) reconnect_peer=(?<reconnectPeer>\d+) save_slot=manual_4 save_write=true save_readback=true path_exists=true'
    $ClientPattern = 'NETWORK_RESILIENCE client first_peer=(?<firstPeer>\d+) reconnect_peer=(?<reconnectPeer>\d+) reconnected=true host_disconnect=true'
    $HostMatch = [regex]::Match($HostText, $HostPattern)
    $ClientMatch = [regex]::Match($ClientText, $ClientPattern)

    if (-not $HostMatch.Success) {
        throw "Host did not prove reconnect and quit-save completion. See $HostLog"
    }
    if (-not $ClientMatch.Success) {
        throw "Client did not prove reconnect and host-disconnect observation. See $ClientLog"
    }
    if (
        [int]$HostMatch.Groups['joins'].Value -lt 2 -or
        [int]$HostMatch.Groups['leaves'].Value -lt 1 -or
        $HostMatch.Groups['firstPeer'].Value -ne $ClientMatch.Groups['firstPeer'].Value -or
        $HostMatch.Groups['reconnectPeer'].Value -ne $ClientMatch.Groups['reconnectPeer'].Value -or
        $ClientMatch.Groups['firstPeer'].Value -eq $ClientMatch.Groups['reconnectPeer'].Value
    ) {
        throw 'Host and client reconnect evidence does not agree.'
    }
    if (($ClientText | Select-String -Pattern 'NetworkSession: connected as peer \d+' -AllMatches).Matches.Count -lt 2) {
        throw 'Client log does not contain both successful ENet connections.'
    }
    if ($ClientText -notmatch 'NetworkSession: host disconnected') {
        throw 'Client did not receive the host-disconnected event after the controlled quit.'
    }
    if (-not (Test-Path -LiteralPath $SaveFile -PathType Leaf)) {
        throw "Controlled host quit did not leave the isolated save file at $SaveFile"
    }
    $SaveText = Get-Content -Raw -LiteralPath $SaveFile
    if ([string]::IsNullOrWhiteSpace($SaveText)) {
        throw 'Controlled host quit produced an empty save file.'
    }
    $null = $SaveText | ConvertFrom-Json
    if (-not [string]::IsNullOrWhiteSpace($HostErrors)) {
        throw "Resilience host wrote to stderr. See $HostErrorLog"
    }
    if (-not [string]::IsNullOrWhiteSpace($ClientErrors)) {
        throw "Resilience client wrote to stderr. See $ClientErrorLog"
    }

    Write-Host "PARK CREW ENet reconnect and host quit-save test: PASS (port=$Port first_peer=$($ClientMatch.Groups['firstPeer'].Value) reconnect_peer=$($ClientMatch.Groups['reconnectPeer'].Value))"
    Write-Host "Isolated save: $SaveFile"
    Write-Host "Host log: $HostLog"
    Write-Host "Client log: $ClientLog"
}
finally {
    if ($HostProcess -ne $null -and -not $HostProcess.HasExited) {
        Stop-Process -Id $HostProcess.Id -Force
    }
    if ($ClientProcess -ne $null -and -not $ClientProcess.HasExited) {
        Stop-Process -Id $ClientProcess.Id -Force
    }
    $env:APPDATA = $OriginalAppData
}
