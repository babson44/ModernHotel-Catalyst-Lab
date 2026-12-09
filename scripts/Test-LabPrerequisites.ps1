#Requires -Version 5.1
<#
.SYNOPSIS
  Read-only preflight check for the ModernHotel Catalyst Lab. Run it BEFORE clicking Deploy to Azure.
.DESCRIPTION
  Checks, for the chosen subscription and region:
    1. You can create role assignments (Owner, or Contributor + User Access Administrator).
    2. The host and physical-server VM sizes are not restricted for your subscription in that region.
    3. There is enough vCPU quota (VM family + total regional).
    4. The Catalyst (Azure Migrate) project can live in that region (otherwise the template uses Central US).
    5. All resource providers used by the lab and the migration journey are registered.
    6. (Optional) The target resource group is in the same region (the template defaults to the RG's region).
  Nothing is created or changed unless you pass -RegisterProviders.
.EXAMPLE
  ./scripts/Test-LabPrerequisites.ps1 -SubscriptionId <id> -Location centralus -ResourceGroup rg-hotel-lab
.EXAMPLE
  ./scripts/Test-LabPrerequisites.ps1 -Location westus2 -RegisterProviders
#>
[CmdletBinding()]
param(
    [string]$SubscriptionId,
    [Parameter(Mandatory)][string]$Location,
    [string]$ResourceGroup,
    [string]$HostVmSize = 'Standard_E16s_v5',
    [string]$PhysicalServerVmSize = 'Standard_B2ms',
    [switch]$SkipPhysicalServer,
    [switch]$RegisterProviders
)
$ErrorActionPreference = 'Stop'
$Location = $Location.ToLowerInvariant().Replace(' ', '')
$results = [System.Collections.Generic.List[object]]::new()
function Add-Result([string]$Check, [ValidateSet('PASS', 'WARN', 'FAIL')][string]$Status, [string]$Detail) {
    $results.Add([pscustomobject]@{ Check = $Check; Status = $Status; Detail = $Detail })
}
function Invoke-AzJson([string[]]$AzArgs) {
    $out = & az @AzArgs -o json 2>$null
    if ($LASTEXITCODE -ne 0) { return $null }
    return ($out | Out-String | ConvertFrom-Json)
}

if (-not (Get-Command az -ErrorAction SilentlyContinue)) { throw 'Azure CLI (az) is required: https://aka.ms/azcli' }
if ($SubscriptionId) { az account set --subscription $SubscriptionId | Out-Null }
$account = Invoke-AzJson @('account', 'show')
if (-not $account) { throw 'Not signed in. Run: az login' }
$sub = $account.id
Write-Host "Subscription: $($account.name) ($sub)  Region: $Location`n"

# 1. Permissions
$perms = Invoke-AzJson @('rest', '--method', 'get', '--url', "https://management.azure.com/subscriptions/$sub/providers/Microsoft.Authorization/permissions?api-version=2022-04-01")
$actions = @($perms.value | ForEach-Object { $_.actions })
$canWrite = $actions -contains '*'
$canAssign = ($actions | Where-Object { $_ -in '*', 'Microsoft.Authorization/*', 'Microsoft.Authorization/roleAssignments/write', 'Microsoft.Authorization/roleAssignments/*' }).Count -gt 0
if ($canWrite -and $canAssign) { Add-Result 'Permissions' 'PASS' 'Can deploy resources and create role assignments' }
elseif ($canWrite) { Add-Result 'Permissions' 'FAIL' 'Missing roleAssignments/write: add User Access Administrator (or Owner)' }
else { Add-Result 'Permissions' 'WARN' 'No subscription-wide write found; make sure you are Owner on the target resource group' }

# 2 + 3. VM size availability and quota
$sizes = @($HostVmSize); if (-not $SkipPhysicalServer) { $sizes += $PhysicalServerVmSize }
$usage = Invoke-AzJson @('vm', 'list-usage', '-l', $Location, '--subscription', $sub)
$needByFamily = @{}; $needTotal = 0
foreach ($size in $sizes) {
    $sku = Invoke-AzJson @('vm', 'list-skus', '-l', $Location, '--size', $size, '--resource-type', 'virtualMachines', '--all', '--subscription', $sub) |
        Where-Object { $_.name -eq $size } | Select-Object -First 1
    if (-not $sku) { Add-Result "VM size $size" 'FAIL' "Not offered in $Location"; continue }
    $blocked = @($sku.restrictions | Where-Object { $_.type -eq 'Location' })
    if ($blocked) { Add-Result "VM size $size" 'FAIL' "Restricted in $Location for this subscription ($($blocked[0].reasonCode)); pick another region" }
    else {
        $zoneNote = if ($sku.restrictions | Where-Object { $_.type -eq 'Zone' }) { ' (some zones restricted; lab is non-zonal, OK)' } else { '' }
        Add-Result "VM size $size" 'PASS' "Available$zoneNote"
    }
    $vcpu = [int](($sku.capabilities | Where-Object name -eq 'vCPUs').value)
    $needByFamily[$sku.family] = [int]$needByFamily[$sku.family] + $vcpu
    $needTotal += $vcpu
}
foreach ($family in $needByFamily.Keys) {
    $u = $usage | Where-Object { $_.name.value -eq $family }
    if (-not $u) { Add-Result "Quota $family" 'WARN' 'Could not read quota'; continue }
    $free = [int]$u.limit - [int]$u.currentValue
    $status = if ($free -ge $needByFamily[$family]) { 'PASS' } else { 'FAIL' }
    Add-Result "Quota $family" $status "Need $($needByFamily[$family]), free $free of $($u.limit)"
}
$total = $usage | Where-Object { $_.name.value -eq 'cores' }
if ($total) {
    $free = [int]$total.limit - [int]$total.currentValue
    $status = if ($free -ge 48) { 'PASS' } elseif ($free -ge $needTotal) { 'WARN' } else { 'FAIL' }
    Add-Result 'Quota total regional vCPUs' $status "Need $needTotal to deploy, ~48 for migration targets; free $free of $($total.limit)"
}

# 4. Catalyst project region
$migrate = Invoke-AzJson @('provider', 'show', '-n', 'Microsoft.Migrate', '--subscription', $sub)
$projectRegions = @($migrate.resourceTypes | Where-Object { $_.resourceType -eq 'migrateprojects' } | ForEach-Object { $_.locations } |
    ForEach-Object { $_.ToLowerInvariant().Replace(' ', '') })
if (-not $projectRegions) { Add-Result 'Catalyst project region' 'WARN' 'Could not read Microsoft.Migrate regions' }
elseif ($projectRegions -contains $Location) { Add-Result 'Catalyst project region' 'PASS' "Project is created in $Location" }
else { Add-Result 'Catalyst project region' 'WARN' "$Location not supported for projects; template places it in Central US automatically" }

# 5. Resource providers (keep in sync with Register-ResourceProviders.ps1)
$providers = 'Microsoft.Migrate', 'Microsoft.OffAzure', 'Microsoft.DependencyMap', 'Microsoft.ApplicationMigration',
    'Microsoft.DataReplication', 'Microsoft.RecoveryServices', 'Microsoft.HybridCompute', 'Microsoft.KeyVault', 'Microsoft.Compute',
    'Microsoft.Network', 'Microsoft.Storage', 'Microsoft.OperationalInsights', 'Microsoft.Sql', 'Microsoft.DBforPostgreSQL',
    'Microsoft.Web', 'Microsoft.App', 'Microsoft.ContainerService', 'Microsoft.ContainerRegistry', 'Microsoft.DataMigration',
    'Microsoft.StorageMover'
$registered = @((Invoke-AzJson @('provider', 'list', '--subscription', $sub, '--query', "[?registrationState=='Registered'].namespace")) |
    ForEach-Object { $_.ToLowerInvariant() })
$missing = @($providers | Where-Object { $registered -notcontains $_.ToLowerInvariant() })
if ($missing.Count -gt 0 -and $RegisterProviders) {
    & (Join-Path $PSScriptRoot 'Register-ResourceProviders.ps1') -SubscriptionId $sub
    $registered = @((Invoke-AzJson @('provider', 'list', '--subscription', $sub, '--query', "[?registrationState=='Registered'].namespace")) |
        ForEach-Object { $_.ToLowerInvariant() })
    $missing = @($providers | Where-Object { $registered -notcontains $_.ToLowerInvariant() })
}
if ($missing.Count -eq 0) { Add-Result 'Resource providers' 'PASS' "All $($providers.Count) registered" }
else { Add-Result 'Resource providers' 'FAIL' "Not registered: $($missing -join ', '). Re-run with -RegisterProviders" }

# 6. Resource group region
if ($ResourceGroup) {
    $rg = Invoke-AzJson @('group', 'show', '-n', $ResourceGroup, '--subscription', $sub)
    if (-not $rg) { Add-Result 'Resource group' 'PASS' "$ResourceGroup does not exist yet; create it in $Location" }
    elseif ($rg.location -eq $Location) { Add-Result 'Resource group' 'PASS' "$ResourceGroup is in $Location" }
    else { Add-Result 'Resource group' 'FAIL' "$ResourceGroup is in $($rg.location): the lab would deploy there. Use a new RG in $Location (or set the 'location' parameter)" }
}

$results | Format-Table -AutoSize -Wrap
$failed = @($results | Where-Object Status -eq 'FAIL')
if ($failed.Count -gt 0) { Write-Host "NOT READY: fix the $($failed.Count) FAIL item(s) above before deploying." -ForegroundColor Red; exit 1 }
Write-Host "READY: deploy to a resource group in $Location." -ForegroundColor Green
