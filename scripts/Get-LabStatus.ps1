#Requires -Version 5.1
<#
.SYNOPSIS
  Shows the ModernHotel Catalyst Lab status: bootstrap phases, nested VMs (state, heartbeat, IP) and app smoke tests.
.PARAMETER OutputPath
  Also write the report as Markdown to this path (the bootstrap writes C:\Lab\LAB-STATUS.md).
.PARAMETER SkipChecks
  Skip the live HTTP/TCP smoke tests (fast; used while the bootstrap is running).
.EXAMPLE
  C:\Lab\scripts\Get-LabStatus.ps1
#>
[CmdletBinding()]
param(
    [string]$OutputPath,
    [switch]$SkipChecks
)
$ErrorActionPreference = 'Stop'

if (-not (Get-Module -Name LabCommon)) {
    $candidates = @((Join-Path $PSScriptRoot 'LabCommon.psm1'), (Join-Path $PSScriptRoot 'host\LabCommon.psm1'), 'C:\Lab\scripts\LabCommon.psm1')
    $mod = $candidates | Where-Object { Test-Path $_ } | Select-Object -First 1
    if (-not $mod) { throw 'LabCommon.psm1 not found next to this script or in C:\Lab\scripts.' }
    Import-Module $mod -DisableNameChecking
}

$manifest = Get-LabManifest
$state = Get-LabState
$lines = New-Object System.Collections.Generic.List[string]
function Add-Line([string]$Text = '') { $lines.Add($Text) }

$status = [string]$state['Status']
Add-Line '# ModernHotel Catalyst Lab - status'
Add-Line ''
Add-Line ("Generated: {0:yyyy-MM-dd HH:mm} UTC on {1}" -f (Get-Date).ToUniversalTime(), $env:COMPUTERNAME)
Add-Line ''
Add-Line "**Bootstrap status:** $status"
if ($state['CurrentPhase']) { Add-Line "**Current phase:** $($state['CurrentPhase'])" }
if ($state['ReleaseRepo']) { Add-Line "**App release:** $($state['ReleaseRepo']) @ $($state['ReleaseTag'])" }
if ($state['WindowsImage']) { Add-Line "**Windows guest image:** $($state['WindowsImage'])" }
if ($state['DataRoot']) { Add-Line "**Lab data:** $($state['DataRoot'])" }
Add-Line ''

# --- Phases ----------------------------------------------------------------------------------------------------------
$phaseNames = 'Disk', 'HyperV', 'Network', 'Secrets', 'Media', 'GuestDisks', 'GuestVMs', 'WaitGuests', 'Workloads', 'SmokeTest', 'Appliance', 'Tools', 'Finalize'
Add-Line '## Bootstrap phases'
Add-Line ''
Add-Line '| Phase | Status | Attempts | Finished (UTC) | Last error |'
Add-Line '|---|---|---|---|---|'
foreach ($p in $phaseNames) {
    $ps = $null
    if ($state['Phases'] -and $state['Phases'].ContainsKey($p)) { $ps = $state['Phases'][$p] }
    if ($ps) {
        $err = ''
        if ($ps['Error']) { $err = ([string]$ps['Error']).Replace('|', '/').Replace("`r", ' ').Replace("`n", ' ') }
        if ($err.Length -gt 140) { $err = $err.Substring(0, 140) + '...' }
        Add-Line ("| {0} | {1} | {2} | {3} | {4} |" -f $p, $ps['Status'], $ps['Attempts'], $ps['EndedUtc'], $err)
    }
    else { Add-Line "| $p | Pending | 0 | | |" }
}
Add-Line ''
Add-Line "Logs: C:\Lab\logs\<phase>.log (overall: C:\Lab\logs\bootstrap.log)"
Add-Line ''

# --- Nested VMs ------------------------------------------------------------------------------------------------------
Add-Line '## Nested VMs (simulated on-premises estate)'
Add-Line ''
Add-Line '| VM | Role | OS | State | Heartbeat | IP (expected / reported) | Memory | Workload |'
Add-Line '|---|---|---|---|---|---|---|---|'
$vmRows = @()
foreach ($g in $manifest.Guests) { $vmRows += @{ Name = $g.Name; Role = $g.Role; Os = $g.Os; IP = $g.IP; MemoryGB = $g.MemoryGB } }
$vmRows += @{ Name = $manifest.Appliance.Name; Role = 'Catalyst appliance'; Os = 'Windows Server (appliance image)'; IP = $manifest.Appliance.IP; MemoryGB = $manifest.Appliance.MemoryGB }
$hyperv = [bool](Get-Command Get-VM -ErrorAction SilentlyContinue)
foreach ($r in $vmRows) {
    $vmState = 'n/a'; $hb = 'n/a'; $reported = ''
    if ($hyperv) {
        $vm = Get-VM -Name $r.Name -ErrorAction SilentlyContinue
        if ($vm) {
            $vmState = [string]$vm.State
            $hbSvc = Get-VMIntegrationService -VM $vm -Name 'Heartbeat' -ErrorAction SilentlyContinue
            if ($hbSvc) { $hb = [string]$hbSvc.PrimaryStatusDescription }
            $reported = ((Get-VMNetworkAdapter -VM $vm).IPAddresses | Where-Object { $_ -match '^\d+\.\d+\.\d+\.\d+$' }) -join ', '
        }
        else { $vmState = 'Not created' }
    }
    $workload = ''
    if ($state['Guests'] -and $state['Guests'].ContainsKey($r.Name)) { $workload = [string]$state['Guests'][$r.Name]['Workload'] }
    Add-Line ("| {0} | {1} | {2} | {3} | {4} | {5} / {6} | {7} GB | {8} |" -f $r.Name, $r.Role, $r.Os, $vmState, $hb, $r.IP, $reported, $r.MemoryGB, $workload)
}
Add-Line ''

# --- Smoke tests -----------------------------------------------------------------------------------------------------
Add-Line '## Application checks (from the host)'
Add-Line ''
if ($SkipChecks) {
    Add-Line '_Skipped while the bootstrap is running. Run C:\Lab\scripts\Get-LabStatus.ps1 for live checks._'
}
else {
    Add-Line '| Check | Result | Detail |'
    Add-Line '|---|---|---|'
    foreach ($t in (Test-LabSmoke -Tests $manifest.SmokeTests)) {
        $res = 'FAIL'
        if ($t.Passed) { $res = 'PASS' }
        Add-Line ("| {0} | {1} | {2} |" -f $t.Test, $res, ([string]$t.Detail).Replace('|', '/'))
    }
}
Add-Line ''

# --- Endpoints -------------------------------------------------------------------------------------------------------
$d = $manifest.DomainSuffix
Add-Line '## Endpoints (reachable from the host / Bastion session)'
Add-Line ''
Add-Line "- Hotel front-end (ASP.NET MVC 5, .NET Framework 4.8): http://hotel-web.$d/"
Add-Line "- Reservation service (WCF): http://hotel-svc.$d/ReservationService.svc  (REST: /ReservationService.svc/rest/health)"
Add-Line "- Loyalty service (Spring Boot 2.7 on Tomcat 9 / Java 8): http://hotel-java.${d}:8080/loyalty/"
Add-Line "- SQL Server 2016: hotel-sql.$d,1433 (database HotelDb, login hotel_app)"
Add-Line "- PostgreSQL 14: hotel-pg.${d}:5432 (database loyalty, role loyalty_app)"
Add-Line "- File share: \\hotel-files.$d\HotelDocs"
Add-Line "- Appliance: $($manifest.Appliance.Name) ($($manifest.Appliance.IP)) - open its console in Hyper-V Manager"
Add-Line ''
Add-Line 'Passwords are in the lab Key Vault (secrets lab-admin-password, hotel-sql-app-password, loyalty-pg-app-password).'
Add-Line 'Next step: docs/02-discover-appliance.md'

$text = $lines -join [Environment]::NewLine
if ($OutputPath) {
    $tmp = "$OutputPath.tmp"
    Set-Content -Path $tmp -Value $text -Encoding UTF8
    Move-Item -Path $tmp -Destination $OutputPath -Force
}
$text
