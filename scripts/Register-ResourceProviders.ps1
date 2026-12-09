#Requires -Version 5.1
<#
.SYNOPSIS
  Registers the Azure resource providers used by the ModernHotel Catalyst Lab (run once per subscription, before deploying).
.EXAMPLE
  ./scripts/Register-ResourceProviders.ps1 -SubscriptionId 00000000-0000-0000-0000-000000000000
#>
[CmdletBinding()]
param(
    [string]$SubscriptionId,
    [switch]$NoWait
)
$ErrorActionPreference = 'Stop'
$providers = @(
    'Microsoft.Migrate'               # Azure Catalyst (Azure Migrate) projects, assessments, waves
    'Microsoft.OffAzure'              # discovery sites (Hyper-V, VMware, physical/servers, import)
    'Microsoft.DependencyMap'         # agentless dependency analysis
    'Microsoft.ApplicationMigration'  # web apps / application discovery
    'Microsoft.DataReplication'       # replication (new data replication stack)
    'Microsoft.RecoveryServices'      # Recovery Services vault used by Hyper-V / agent-based replication
    'Microsoft.HybridCompute'         # Azure Arc (Arc-based discovery / onboarding of the physical server)
    'Microsoft.KeyVault'
    'Microsoft.Compute'
    'Microsoft.Network'
    'Microsoft.Storage'
    'Microsoft.OperationalInsights'
    'Microsoft.Sql'                   # SQL MI / SQL DB targets
    'Microsoft.DBforPostgreSQL'
    'Microsoft.Web'                   # App Service target
    'Microsoft.App'                   # Container Apps target
    'Microsoft.ContainerService'      # AKS target
    'Microsoft.ContainerRegistry'
    'Microsoft.DataMigration'         # Azure Database Migration Service
    'Microsoft.StorageMover'          # Files -> Azure Files
)

if (-not (Get-Command az -ErrorAction SilentlyContinue)) { throw 'Azure CLI (az) is required: https://aka.ms/azcli' }
if ($SubscriptionId) { az account set --subscription $SubscriptionId | Out-Null }
$sub = az account show --query '{name:name, id:id}' -o tsv
Write-Host "Subscription: $sub"

foreach ($p in $providers) {
    $state = az provider show --namespace $p --query registrationState -o tsv 2>$null
    if ($state -eq 'Registered') { Write-Host ("{0,-34} already registered" -f $p); continue }
    Write-Host ("{0,-34} registering..." -f $p)
    az provider register --namespace $p | Out-Null
}
if ($NoWait) { return }
$deadline = (Get-Date).AddMinutes(15)
do {
    $pending = @($providers | Where-Object { (az provider show --namespace $_ --query registrationState -o tsv 2>$null) -ne 'Registered' })
    if ($pending.Count -eq 0) { break }
    Write-Host "Waiting for: $($pending -join ', ')"
    Start-Sleep -Seconds 20
} while ((Get-Date) -lt $deadline)
if ($pending.Count -gt 0) { Write-Warning "Still registering after 15 minutes: $($pending -join ', ') (this is usually fine; re-run later to confirm)." }
else { Write-Host 'All resource providers are registered.' }
