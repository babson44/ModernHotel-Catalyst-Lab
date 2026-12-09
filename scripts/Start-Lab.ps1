#Requires -Version 5.1
#Requires -RunAsAdministrator
<#
.SYNOPSIS
  Starts the nested lab VMs in dependency order (databases first, then services, then web tiers, then the appliance).
.DESCRIPTION
  Run on the Hyper-V host after it was deallocated (auto-shutdown) and started again. VMs are configured with
  AutomaticStartAction=Start, so this script is only needed if you stopped them manually or want ordered startup.
#>
[CmdletBinding()]
param(
    [switch]$SkipAppliance,
    [int]$DelaySeconds = 30
)
$ErrorActionPreference = 'Stop'
$order = @(
    @('hotel-sql', 'hotel-pg', 'hotel-files'),
    @('hotel-svc', 'hotel-java'),
    @('hotel-web'),
    @('azmigrate-appliance')
)
foreach ($tier in $order) {
    $started = $false
    foreach ($name in $tier) {
        if ($SkipAppliance -and $name -eq 'azmigrate-appliance') { continue }
        $vm = Get-VM -Name $name -ErrorAction SilentlyContinue
        if (-not $vm) { continue }
        if ($vm.State -ne 'Running') { Write-Host "Starting $name"; Start-VM -VM $vm; $started = $true }
        else { Write-Host "$name already running" }
    }
    if ($started) { Start-Sleep -Seconds $DelaySeconds }
}
# Any other lab VMs not in the list (for example ones you added)
Get-VM | Where-Object { $_.State -ne 'Running' -and -not ($SkipAppliance -and $_.Name -eq 'azmigrate-appliance') } | ForEach-Object { Write-Host "Starting $($_.Name)"; Start-VM -VM $_ }
Write-Host 'Done. Check C:\Lab\scripts\Get-LabStatus.ps1 in ~3 minutes.'
