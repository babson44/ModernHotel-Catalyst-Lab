#Requires -Version 5.1
#Requires -RunAsAdministrator
<#
.SYNOPSIS
  Cleanly shuts down the nested lab VMs (web tiers first, databases last) before you stop/deallocate the host.
.DESCRIPTION
  VMs that are being replicated by Azure Catalyst keep replicating only while they run; stopping them pauses delta sync.
#>
[CmdletBinding()]
param([int]$TimeoutSeconds = 300)
$ErrorActionPreference = 'Stop'
$order = @('azmigrate-appliance', 'hotel-web', 'hotel-java', 'hotel-svc', 'hotel-files', 'hotel-pg', 'hotel-sql')
$names = @($order) + @(Get-VM | Where-Object { $order -notcontains $_.Name } | ForEach-Object Name)
foreach ($name in $names) {
    $vm = Get-VM -Name $name -ErrorAction SilentlyContinue
    if (-not $vm -or $vm.State -eq 'Off') { continue }
    Write-Host "Shutting down $name"
    $job = Start-Job -ScriptBlock { param($n) Stop-VM -Name $n -Force } -ArgumentList $name
    if (-not (Wait-Job $job -Timeout $TimeoutSeconds)) {
        Write-Warning "$name did not shut down within $TimeoutSeconds s; turning it off."
        Stop-Job $job
        Stop-VM -Name $name -TurnOff -Force
    }
    Remove-Job $job -Force
}
Write-Host 'All lab VMs are off. You can now stop (deallocate) the host VM from the Azure portal or with az vm deallocate.'
