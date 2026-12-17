#Requires -Version 5.1
<#
.SYNOPSIS
  Registers the resource providers and preview features the ModernHotel Catalyst Lab needs (run once per subscription).
.DESCRIPTION
  The list lives in scripts/lab-requirements.json (downloaded from GitHub if this script runs on its own).
  Registration is free and changes nothing else. Feature flags (for example Microsoft.Network/AllowBringYourOwnPublicIpAddress,
  which internal and MCAPS subscriptions need before ANY public IP can be created) are registered first, then their
  provider is re-registered so the flag takes effect.
  Test-LabPrerequisites.ps1 -Fix calls this script for you.
.EXAMPLE
  ./scripts/Register-ResourceProviders.ps1 -SubscriptionId 00000000-0000-0000-0000-000000000000
.EXAMPLE
  ./scripts/Register-ResourceProviders.ps1 -Group deploy -NoWait
#>
[CmdletBinding()]
param(
    [string]$SubscriptionId,
    [ValidateSet('deploy', 'catalyst', 'waves', 'foundry')][string[]]$Group = @('deploy', 'catalyst', 'waves', 'foundry'),
    [int]$TimeoutMinutes = 15,
    [switch]$NoWait
)
$ErrorActionPreference = 'Stop'
$RequirementsUrl = 'https://raw.githubusercontent.com/babson44/ModernHotel-Catalyst-Lab/main/scripts/lab-requirements.json'

function Get-LabRequirements {
    $local = if ($PSScriptRoot) { Join-Path $PSScriptRoot 'lab-requirements.json' } else { $null }
    if ($local -and (Test-Path $local)) { return (Get-Content $local -Raw | ConvertFrom-Json) }
    Write-Host "lab-requirements.json not found next to the script; downloading $RequirementsUrl"
    return (Invoke-RestMethod -Uri $RequirementsUrl -UseBasicParsing)
}
function Get-ProviderStates {
    $map = @{}
    $list = az provider list --query '[].{n:namespace, s:registrationState}' -o json 2>$null | Out-String | ConvertFrom-Json
    foreach ($p in $list) { $map[$p.n.ToLowerInvariant()] = $p.s }
    return $map
}
function Get-FeatureState([string]$Namespace, [string]$Name) {
    $s = az feature show --namespace $Namespace --name $Name --query properties.state -o tsv 2>$null
    if ($LASTEXITCODE -ne 0 -or -not $s) { return 'NotRegistered' }
    return $s
}

if (-not (Get-Command az -ErrorAction SilentlyContinue)) { throw 'Azure CLI (az) is required: https://aka.ms/azcli' }
if ($SubscriptionId) { az account set --subscription $SubscriptionId | Out-Null }
$sub = az account show --query '{name:name, id:id}' -o tsv
if ($LASTEXITCODE -ne 0) { throw 'Not signed in. Run: az login' }
Write-Host "Subscription: $sub"

$req = Get-LabRequirements
$providers = @($req.providers | Where-Object { $Group -contains $_.group } | ForEach-Object { $_.namespace })
$features = @($req.features | Where-Object { $Group -contains $_.group })

# 1. Feature flags first: they can take the longest.
foreach ($f in $features) {
    $id = "$($f.namespace)/$($f.name)"
    $state = Get-FeatureState $f.namespace $f.name
    if ($state -eq 'Registered') { Write-Host ("{0,-60} already registered" -f "feature $id"); continue }
    Write-Host ("{0,-60} registering..." -f "feature $id")
    az feature register --namespace $f.namespace --name $f.name -o none 2>$null
    if ($LASTEXITCODE -ne 0) { Write-Warning "Could not register feature $id. It is only required on internal/MCAPS subscriptions; elsewhere you can ignore this." }
}

# 2. Providers.
$states = Get-ProviderStates
foreach ($p in $providers) {
    if ($states[$p.ToLowerInvariant()] -eq 'Registered') { Write-Host ("{0,-60} already registered" -f $p); continue }
    Write-Host ("{0,-60} registering..." -f $p)
    az provider register --namespace $p -o none
}
if ($NoWait) { Write-Host 'Registration requested (not waiting). Re-run later, or run Test-LabPrerequisites.ps1, to confirm.'; return }

# 3. Wait. A feature flag only takes effect after its provider is registered again.
$deadline = (Get-Date).AddMinutes($TimeoutMinutes)
$reRegistered = @{}
do {
    $pending = @()
    foreach ($f in $features) {
        $id = "$($f.namespace)/$($f.name)"
        $state = Get-FeatureState $f.namespace $f.name
        if ($state -ne 'Registered') { $pending += "feature $id ($state)"; continue }
        if ($f.reRegisterProvider -and -not $reRegistered[$id]) {
            Write-Host "Feature $id is Registered; re-registering $($f.namespace) so it takes effect."
            az provider register --namespace $f.namespace -o none
            $reRegistered[$id] = $true
        }
    }
    $states = Get-ProviderStates
    $pending += @($providers | Where-Object { $states[$_.ToLowerInvariant()] -ne 'Registered' })
    if ($pending.Count -eq 0) { break }
    Write-Host "Waiting for: $($pending -join ', ')"
    Start-Sleep -Seconds 20
} while ((Get-Date) -lt $deadline)

if ($pending.Count -gt 0) {
    Write-Warning "Still pending after $TimeoutMinutes minutes: $($pending -join ', '). Feature flags can stay 'Pending' for a while; re-run this script (or Test-LabPrerequisites.ps1) later and deploy once everything shows Registered."
}
else { Write-Host 'All resource providers and features are registered.' }
