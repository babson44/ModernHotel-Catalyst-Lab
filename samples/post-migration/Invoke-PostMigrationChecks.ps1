#Requires -Version 5.1
<#
.SYNOPSIS
  Sample post-migration script for a rehosted Windows server (wave 3: hotel-legacy-phys -> Azure VM).
.DESCRIPTION
  Use it as a Catalyst wave "Custom script" step that runs on the TARGET VM after it's created (docs/05b-execute-waves.md,
  Wave 3). Catalyst treats exit code 0 as success and anything else as a failed step.

  Put it in the script store first:
    Windows : %ProgramData%\Microsoft Azure\ScriptStore\
    Linux   : /var/opt/microsoft/azuremigrate/scriptstore

  It does the usual first checks after a lift-and-shift:
    1. Brings data disks online (Windows keeps "new" SAN disks offline after a move).
    2. Checks the Azure VM guest agent is running.
    3. Checks the VM got an IP in the expected landing-zone subnet.
    4. Writes a log to C:\PostMigration\post-migration.log.
#>
[CmdletBinding()]
param(
    [string]$ExpectedSubnetPrefix = '10.20.1.'   # snet-migrated-vms in vnet-lz-<prefix>
)
$ErrorActionPreference = 'Stop'
$logDir = 'C:\PostMigration'
New-Item -ItemType Directory -Path $logDir -Force | Out-Null
$log = Join-Path $logDir 'post-migration.log'
function Write-Log([string]$m) { $line = '{0} {1}' -f (Get-Date -Format s), $m; Add-Content -Path $log -Value $line; Write-Output $line }

$failed = $false
try {
    Write-Log "Post-migration checks on $env:COMPUTERNAME"

    $offline = @(Get-Disk | Where-Object { $_.IsOffline })
    foreach ($d in $offline) {
        Write-Log "Bringing disk $($d.Number) online"
        Set-Disk -Number $d.Number -IsOffline $false
        Set-Disk -Number $d.Number -IsReadOnly $false
    }
    if ($offline.Count -eq 0) { Write-Log 'All disks online' }

    $agent = Get-Service -Name WindowsAzureGuestAgent -ErrorAction SilentlyContinue
    if ($agent -and $agent.Status -eq 'Running') { Write-Log 'Azure VM guest agent running' }
    else { Write-Log 'WARNING: Azure VM guest agent not running (install it from https://aka.ms/vmagentwin)'; $failed = $true }

    $ips = Get-NetIPAddress -AddressFamily IPv4 | Where-Object { $_.IPAddress -notlike '127.*' -and $_.IPAddress -notlike '169.254.*' } | ForEach-Object IPAddress
    Write-Log "IPv4: $($ips -join ', ')"
    if (-not ($ips | Where-Object { $_.StartsWith($ExpectedSubnetPrefix) })) { Write-Log "WARNING: no IP in $ExpectedSubnetPrefix*"; $failed = $true }
}
catch {
    Write-Log "ERROR: $($_.Exception.Message)"
    $failed = $true
}
if ($failed) { Write-Log 'Result: FAILED'; exit 1 }
Write-Log 'Result: OK'
exit 0
