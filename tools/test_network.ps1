$ErrorActionPreference = 'Stop'

$Godot = 'D:\Projects\Godot\Godot_v4.6.3-stable_win64.exe\Godot_v4.6.3-stable_win64_console.exe'
$Project = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$OutputDirectory = Join-Path $Project '.local\network-test'
$Stamp = Get-Date -Format 'yyyyMMdd-HHmmss-fff'
$HostLog = Join-Path $OutputDirectory "host-$Stamp.log"
$HostErrorLog = Join-Path $OutputDirectory "host-$Stamp.err.log"
$ClientALog = Join-Path $OutputDirectory "client-a-$Stamp.log"
$ClientAErrorLog = Join-Path $OutputDirectory "client-a-$Stamp.err.log"
$ClientBLog = Join-Path $OutputDirectory "client-b-$Stamp.log"
$ClientBErrorLog = Join-Path $OutputDirectory "client-b-$Stamp.err.log"

New-Item -ItemType Directory -Force -Path $OutputDirectory | Out-Null

$HostProcess = Start-Process -FilePath $Godot `
    -ArgumentList @('--headless', '--path', $Project, '--quit-after', '600', '--', '--server', '--network-smoke=host') `
    -RedirectStandardOutput $HostLog -RedirectStandardError $HostErrorLog `
    -WindowStyle Hidden -PassThru

Start-Sleep -Milliseconds 700

$ClientAProcess = Start-Process -FilePath $Godot `
    -ArgumentList @('--headless', '--path', $Project, '--quit-after', '500', '--', '--client=127.0.0.1', '--network-smoke=client') `
    -RedirectStandardOutput $ClientALog -RedirectStandardError $ClientAErrorLog `
    -WindowStyle Hidden -PassThru

$ClientBProcess = Start-Process -FilePath $Godot `
    -ArgumentList @('--headless', '--path', $Project, '--quit-after', '500', '--', '--client=127.0.0.1', '--network-smoke=client') `
    -RedirectStandardOutput $ClientBLog -RedirectStandardError $ClientBErrorLog `
    -WindowStyle Hidden -PassThru

$ClientAProcess | Wait-Process -Timeout 15
$ClientBProcess | Wait-Process -Timeout 15
$HostProcess | Wait-Process -Timeout 15

$HostText = Get-Content -Raw -LiteralPath $HostLog
$ClientAText = Get-Content -Raw -LiteralPath $ClientALog
$ClientBText = Get-Content -Raw -LiteralPath $ClientBLog
$HostErrors = Get-Content -Raw -LiteralPath $HostErrorLog
$ClientAErrors = Get-Content -Raw -LiteralPath $ClientAErrorLog
$ClientBErrors = Get-Content -Raw -LiteralPath $ClientBErrorLog

if ($HostText -notmatch 'NetworkSession: hosting UDP 27341 as peer 1') {
    throw "Host did not start correctly. See $HostLog"
}
if (($HostText | Select-String -Pattern 'NetworkSession: peer \d+ connected' -AllMatches).Matches.Count -lt 2) {
    throw "Host did not observe two clients. See $HostLog"
}
$HostPattern = 'NETWORK_SMOKE host_state=Running peers=3 avatars=2 ride_avatars=2 passengers=2 weather=LIGHT_RAIN rain_visual=true power_online=true ride_power=true builds=2 upgrade=true objectives=4 claims=2 day=2 phase=Preparation cash=(?<cash>-?\d+) report_day=(?<reportDay>\d+) report_net=(?<reportNet>-?\d+) guests=6 guest_dest=(?<guestDest>\d+) drink_ice=false toilet_stalls=3 staff_duty=3 client_matches=2'
$ClientPattern = 'NETWORK_SMOKE client_state=Running peer=\d+ avatars=2 passenger=true motion=true weather=LIGHT_RAIN rain_visual=true power_online=true ride_power=true builds=2 upgrade=true objectives=4 claims=2 day=2 phase=Preparation cash=(?<cash>-?\d+) report_day=(?<reportDay>\d+) report_net=(?<reportNet>-?\d+) guests=6 guest_dest=(?<guestDest>\d+) drink_ice=false toilet_stalls=3 staff_duty=3 ops_snapshots=(?<opsSnapshots>\d+) matches=true'
$HostMatch = [regex]::Match($HostText, $HostPattern)
$ClientAMatch = [regex]::Match($ClientAText, $ClientPattern)
$ClientBMatch = [regex]::Match($ClientBText, $ClientPattern)

if (-not $HostMatch.Success) {
    throw "Host did not synchronize the complete authoritative gameplay and operations state. See $HostLog"
}
if ($ClientAText -notmatch 'NetworkSession: connected as peer \d+' -or -not $ClientAMatch.Success) {
	throw "Client A did not receive the complete authoritative smoke state. See $ClientALog"
}
if ($ClientBText -notmatch 'NetworkSession: connected as peer \d+' -or -not $ClientBMatch.Success) {
	throw "Client B did not receive the complete authoritative smoke state. See $ClientBLog"
}
$ExpectedCash = $HostMatch.Groups['cash'].Value
$ExpectedReportDay = $HostMatch.Groups['reportDay'].Value
$ExpectedReportNet = $HostMatch.Groups['reportNet'].Value
$ExpectedGuestDestination = $HostMatch.Groups['guestDest'].Value
foreach ($ClientMatch in @($ClientAMatch, $ClientBMatch)) {
	if (
		$ClientMatch.Groups['cash'].Value -ne $ExpectedCash -or
		$ClientMatch.Groups['reportDay'].Value -ne $ExpectedReportDay -or
		$ClientMatch.Groups['reportNet'].Value -ne $ExpectedReportNet -or
		$ClientMatch.Groups['guestDest'].Value -ne $ExpectedGuestDestination -or
		[int]$ClientMatch.Groups['opsSnapshots'].Value -lt 2
	) {
		throw 'Host and clients did not converge on identical finance and park-operations state.'
	}
}
if (-not [string]::IsNullOrWhiteSpace($HostErrors)) {
    throw "Host wrote to stderr. See $HostErrorLog"
}
if (-not [string]::IsNullOrWhiteSpace($ClientAErrors)) {
    throw "Client A wrote to stderr. See $ClientAErrorLog"
}
if (-not [string]::IsNullOrWhiteSpace($ClientBErrors)) {
    throw "Client B wrote to stderr. See $ClientBErrorLog"
}

Write-Host "PARK CREW ENet authoritative operations sync test: PASS (weather=LIGHT_RAIN power_online=true cash=$ExpectedCash report_day=$ExpectedReportDay report_net=$ExpectedReportNet guest_dest=$ExpectedGuestDestination)"
Write-Host "Host log: $HostLog"
Write-Host "Client A log: $ClientALog"
Write-Host "Client B log: $ClientBLog"
