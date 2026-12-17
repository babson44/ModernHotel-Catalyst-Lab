#Requires -Version 5.1
<#
.SYNOPSIS
  Preflight for the ModernHotel Catalyst Lab. Run it in Azure Cloud Shell BEFORE clicking Deploy to Azure:
  step 0.1 'pwsh ./scripts/Test-LabPrerequisites.ps1 -FindRegion', then step 0.2 = the 'Next:' line it prints.
  ('pwsh' makes it work from both the PowerShell and the Bash Cloud Shell.)
.DESCRIPTION
  Checks, for the chosen subscription and region:
    1. You can create role assignments (Owner, or Contributor + User Access Administrator).
    2. The host and physical-server VM sizes are offered to your subscription in that region, with enough vCPU quota.
       If not, it lists sizes that DO work there (alternatives from scripts/lab-requirements.json).
    3. The Catalyst (Azure Migrate) project can live in that region (otherwise the template uses Central US).
    4. Every resource provider and feature flag in scripts/lab-requirements.json is registered
       (including Microsoft.Network/AllowBringYourOwnPublicIpAddress, required on internal/MCAPS subscriptions).
    5. The migration-wave targets (AKS, App Service, Container Apps, SQL MI, PostgreSQL, Storage Mover, DMS) can be
       created in the same region later (warnings only: they are deployed at wave time, not by the button).
    6. (Optional) The target resource group is in the same region.
  Read-only unless you pass -Fix, which registers missing providers and features (free).

  -FindRegion scans several regions and ranks them, so you can pick one where everything above works.
.EXAMPLE
  ./scripts/Test-LabPrerequisites.ps1 -Location centralus -ResourceGroup rg-hotel-lab -Fix
.EXAMPLE
  ./scripts/Test-LabPrerequisites.ps1 -FindRegion
.EXAMPLE
  ./scripts/Test-LabPrerequisites.ps1 -FindRegion -Lite -Regions westus2,swedencentral,uksouth
#>
[CmdletBinding(DefaultParameterSetName = 'Region')]
param(
    [string]$SubscriptionId,
    [Parameter(ParameterSetName = 'Region', Mandatory)][string]$Location,
    [Parameter(ParameterSetName = 'Region')][string]$ResourceGroup,
    [Parameter(ParameterSetName = 'Find', Mandatory)][switch]$FindRegion,
    [Parameter(ParameterSetName = 'Find')][string[]]$Regions = @(
        'centralus', 'westus2', 'eastus2', 'northcentralus', 'westus3', 'southcentralus', 'eastus', 'canadacentral',
        'swedencentral', 'northeurope', 'westeurope', 'uksouth', 'francecentral', 'germanywestcentral',
        'australiaeast', 'southeastasia', 'japaneast', 'centralindia'),
    [string]$HostVmSize = 'Standard_E16s_v5',
    [string]$PhysicalServerVmSize = 'Standard_B2ms',
    [switch]$Lite,
    [switch]$SkipPhysicalServer,
    [Alias('RegisterProviders')][switch]$Fix
)
$ErrorActionPreference = 'Stop'
$RepoRaw = 'https://raw.githubusercontent.com/babson44/ModernHotel-Catalyst-Lab/main/scripts/'
$RequiredGroups = @('deploy', 'catalyst')
if ($Lite -and $PSBoundParameters.Keys -notcontains 'HostVmSize') { $HostVmSize = 'Standard_E8s_v5' }

$results = [System.Collections.Generic.List[object]]::new()
function Add-Result([string]$Check, [ValidateSet('PASS', 'WARN', 'FAIL')][string]$Status, [string]$Detail) {
    $results.Add([pscustomobject]@{ Check = $Check; Status = $Status; Detail = $Detail })
}
function Invoke-AzJson([string[]]$AzArgs) {
    $out = & az @AzArgs -o json 2>$null
    if ($LASTEXITCODE -ne 0) { return $null }
    return ($out | Out-String | ConvertFrom-Json)
}
function Get-LabRequirements {
    $local = if ($PSScriptRoot) { Join-Path $PSScriptRoot 'lab-requirements.json' } else { $null }
    if ($local -and (Test-Path $local)) { return (Get-Content $local -Raw | ConvertFrom-Json) }
    return (Invoke-RestMethod -Uri ($RepoRaw + 'lab-requirements.json') -UseBasicParsing)
}
function Get-RegionSkus([string]$Loc) {
    $index = @{}
    $skus = Invoke-AzJson @('vm', 'list-skus', '-l', $Loc, '--resource-type', 'virtualMachines', '--all', '--subscription', $script:sub)
    foreach ($s in @($skus)) { if ($s.name -and -not $index.ContainsKey($s.name)) { $index[$s.name] = $s } }
    return $index
}
function Get-RegionUsage([string]$Loc) {
    $map = @{}
    foreach ($u in @(Invoke-AzJson @('vm', 'list-usage', '-l', $Loc, '--subscription', $script:sub))) {
        if ($u.name.value) { $map[$u.name.value.ToLowerInvariant()] = $u }
    }
    return $map
}
function Get-SizeInfo([hashtable]$Skus, [string]$Size) {
    $s = $Skus[$Size]
    if (-not $s) { return [pscustomobject]@{ Size = $Size; Offered = $false; Restricted = $false; Reason = 'not offered in this region'; Vcpu = 0; Family = '' } }
    $blocked = @($s.restrictions | Where-Object { $_.type -eq 'Location' })
    $vcpu = [int](($s.capabilities | Where-Object name -eq 'vCPUs').value)
    $reason = if ($blocked) { "restricted for this subscription ($($blocked[0].reasonCode))" } else { '' }
    return [pscustomobject]@{ Size = $Size; Offered = $true; Restricted = [bool]$blocked; Reason = $reason; Vcpu = $vcpu; Family = [string]$s.family }
}
function Get-FreeQuota([hashtable]$Usage, [string]$Name) {
    $u = $Usage[$Name.ToLowerInvariant()]
    if (-not $u) { return $null }
    return ([int]$u.limit - [int]$u.currentValue)
}
# First sizes in $Candidates that are offered, unrestricted and fit in the free family + regional quota.
function Find-UsableSizes([hashtable]$Skus, [hashtable]$Usage, [string[]]$Candidates, [int]$ExtraRegionalVcpu, [int]$Max) {
    $found = @()
    $regionalFree = Get-FreeQuota $Usage 'cores'
    foreach ($c in $Candidates) {
        $i = Get-SizeInfo $Skus $c
        if (-not $i.Offered -or $i.Restricted) { continue }
        $famFree = Get-FreeQuota $Usage $i.Family
        if ($null -ne $famFree -and $famFree -lt $i.Vcpu) { continue }
        if ($null -ne $regionalFree -and $regionalFree -lt ($i.Vcpu + $ExtraRegionalVcpu)) { continue }
        $found += $c
        if ($found.Count -ge $Max) { break }
    }
    return , $found
}
function Get-ProviderIndex {
    $index = @{}
    foreach ($p in @(Invoke-AzJson @('provider', 'list', '--subscription', $script:sub, '--expand', 'resourceTypes/locations'))) {
        $index[$p.namespace.ToLowerInvariant()] = $p
    }
    return $index
}
function Test-ResourceTypeInRegion($ProviderIndex, [string]$Namespace, [string]$Type, [string]$Loc) {
    $p = $ProviderIndex[$Namespace.ToLowerInvariant()]
    if (-not $p) { return $null }
    $rt = $p.resourceTypes | Where-Object { $_.resourceType -eq $Type } | Select-Object -First 1
    if (-not $rt -or -not $rt.locations) { return $null }
    $locs = @($rt.locations | ForEach-Object { $_.ToLowerInvariant().Replace(' ', '') })
    return ($locs -contains $Loc)
}
function Get-PostgresRestriction([string]$Loc) {
    $r = Invoke-AzJson @('rest', '--method', 'get', '--url', "https://management.azure.com/subscriptions/$script:sub/providers/Microsoft.DBforPostgreSQL/locations/$Loc/capabilities?api-version=2024-08-01")
    if (-not $r) { return 'could not read capabilities' }
    $cap = @($r.value)[0]
    if ($cap.restricted -eq 'Enabled') { return "restricted for this subscription $($cap.reason)".Trim() }
    $b1 = @($cap.supportedServerEditions | Where-Object name -eq 'Burstable' | ForEach-Object { $_.supportedServerSkus } | Where-Object name -eq 'Standard_B1ms')
    if (-not $b1) { return 'Burstable Standard_B1ms not offered' }
    return ''
}
function Get-SqlMiRestriction([string]$Loc) {
    $r = Invoke-AzJson @('rest', '--method', 'get', '--url', "https://management.azure.com/subscriptions/$script:sub/providers/Microsoft.Sql/locations/$Loc/capabilities?api-version=2021-11-01", '--uri-parameters', 'include=supportedManagedInstanceVersions')
    if (-not $r) { return 'could not read capabilities' }
    if ($r.reason) { return ([string]$r.reason).TrimEnd('.', ' ') }
    $gp = @($r.supportedManagedInstanceVersions | ForEach-Object { $_.supportedEditions } | Where-Object name -eq 'GeneralPurpose' |
        ForEach-Object { $_.supportedFamilies } | Where-Object { $_.name -eq 'Gen5' -and $_.status -ne 'Disabled' })
    if (-not $gp) { return 'General Purpose Gen5 not offered' }
    return ''
}
function Get-FeatureState([string]$Namespace, [string]$Name) {
    $s = az feature show --namespace $Namespace --name $Name --subscription $script:sub --query properties.state -o tsv 2>$null
    if ($LASTEXITCODE -ne 0 -or -not $s) { return 'NotRegistered' }
    return $s
}
function Invoke-Registration {
    $script_ = if ($PSScriptRoot) { Join-Path $PSScriptRoot 'Register-ResourceProviders.ps1' } else { $null }
    if (-not $script_ -or -not (Test-Path $script_)) {
        $script_ = Join-Path ([IO.Path]::GetTempPath()) 'Register-ResourceProviders.ps1'
        Invoke-WebRequest -Uri ($RepoRaw + 'Register-ResourceProviders.ps1') -OutFile $script_ -UseBasicParsing
    }
    & $script_ -SubscriptionId $script:sub
}

if (-not (Get-Command az -ErrorAction SilentlyContinue)) { throw 'Azure CLI (az) is required: https://aka.ms/azcli (or use Azure Cloud Shell)' }
if ($SubscriptionId) { az account set --subscription $SubscriptionId | Out-Null }
$account = Invoke-AzJson @('account', 'show')
if (-not $account) { throw 'Not signed in. Run: az login' }
$script:sub = $account.id
$req = Get-LabRequirements
$rc = $req.regionChecks
$hostCandidates = if ($Lite) { @($rc.liteHostSizes) } else { @($rc.hostSizes) }
$physVcpu = if ($SkipPhysicalServer) { 0 } else { 2 }

# ------------------------------------------------------------------------------------------------------------
# -FindRegion: rank candidate regions
# ------------------------------------------------------------------------------------------------------------
if ($FindRegion) {
    # 'pwsh ./script.ps1 -Regions a,b' passes one string, not an array.
    $Regions = @($Regions | ForEach-Object { $_ -split '[,\s]+' } | Where-Object { $_ } | ForEach-Object { $_.ToLowerInvariant() })
    $profileName = if ($Lite) { 'Lite (64 GB host)' } else { 'Full (128 GB host)' }
    Write-Host "Subscription: $($account.name) ($script:sub)  Profile: $profileName"
    Write-Host "Scanning $($Regions.Count) regions (about 15 seconds each)...`n"
    $providers = Get-ProviderIndex
    $migrate = $providers['microsoft.migrate']
    $projectRegions = @($migrate.resourceTypes | Where-Object { $_.resourceType -eq 'migrateprojects' } | ForEach-Object { $_.locations } |
        ForEach-Object { $_.ToLowerInvariant().Replace(' ', '') })
    $rows = @()
    $n = 0
    foreach ($loc in $Regions) {
        $n++
        $loc = $loc.ToLowerInvariant().Replace(' ', '')
        Write-Progress -Activity 'Scanning regions' -Status $loc -PercentComplete (100 * $n / $Regions.Count)
        $skus = Get-RegionSkus $loc
        if ($skus.Count -eq 0) { $rows += [pscustomobject]@{ Region = $loc; Verdict = 'NO'; HostSize = '-'; Physical = '-'; Catalyst = '-'; WaveTargets = 'region not available to this subscription'; Score = 99 }; continue }
        $usage = Get-RegionUsage $loc
        $hostOk = Find-UsableSizes $skus $usage $hostCandidates $physVcpu 2
        $physOk = if ($SkipPhysicalServer) { @('(skipped)') } else { Find-UsableSizes $skus $usage @($rc.physicalServerSizes) 16 1 }
        $issues = @()
        foreach ($t in $rc.targetVmSizes) {
            $i = Get-SizeInfo $skus $t.size
            if (-not $i.Offered -or $i.Restricted) { $issues += "$($t.size) ($($t.why))" }
        }
        foreach ($t in $rc.resourceTypes) {
            if ((Test-ResourceTypeInRegion $providers $t.namespace $t.type $loc) -eq $false) { $issues += $t.why }
        }
        if (Get-PostgresRestriction $loc) { $issues += 'PostgreSQL flexible server' }
        if (Get-SqlMiRestriction $loc) { $issues += 'SQL Managed Instance' }
        $catalyst = if ($projectRegions -contains $loc) { 'in region' } else { 'Central US' }
        $verdict = if ($hostOk.Count -eq 0 -or $physOk.Count -eq 0) { 'NO' } elseif ($issues.Count -eq 0) { 'BEST' } else { 'OK' }
        $score = if ($verdict -eq 'NO') { 50 } else { $issues.Count }
        $rows += [pscustomobject]@{
            Region      = $loc
            Verdict     = $verdict
            HostSize    = if ($hostOk.Count) { $hostOk -join ', ' } else { 'none with quota' }
            Physical    = if ($physOk.Count) { $physOk -join ', ' } else { 'none with quota' }
            Catalyst    = $catalyst
            WaveTargets = if ($issues.Count) { 'blocked: ' + ($issues -join '; ') } else { 'all available' }
            Score       = $score
        }
    }
    Write-Progress -Activity 'Scanning regions' -Completed
    $ranked = @($rows | Sort-Object Score, @{ Expression = { [array]::IndexOf($Regions, $_.Region) } })
    $ranked | Select-Object Region, Verdict, HostSize, Physical, Catalyst, WaveTargets | Format-Table -AutoSize -Wrap | Out-Host
    $best = $ranked | Where-Object Verdict -ne 'NO' | Select-Object -First 1
    if (-not $best) {
        Write-Host 'No scanned region can run the lab host for this subscription. Request quota (docs/00b-regions-and-sizes.md) or try -Lite / other -Regions.' -ForegroundColor Red
        exit 1
    }
    $bestHost = ($best.HostSize -split ', ')[0]
    $bestPhys = ($best.Physical -split ', ')[0]
    Write-Host "Recommended: region $($best.Region), hostVmSize $bestHost$(if (-not $SkipPhysicalServer) { ", physicalServerVmSize $bestPhys" })." -ForegroundColor Green
    if ($best.Verdict -eq 'OK') { Write-Host 'Some wave targets are blocked there; those waves need another region or a quota/support request (see WaveTargets).' -ForegroundColor Yellow }
    $cmd = 'pwsh ./scripts/Test-LabPrerequisites.ps1 -Fix'
    if ($Lite) { $cmd += ' -Lite' }
    if ($SkipPhysicalServer) { $cmd += ' -SkipPhysicalServer' }
    Write-Host ''
    Write-Host 'Step 0.2: pick a BEST (or OK) region from the table and run the line below (it prepares that region, free).' -ForegroundColor Cyan
    Write-Host 'Your recommended region is already filled in; to use another one, change the last word. VM sizes are picked automatically.'
    Write-Host "Next: $cmd -Location $($best.Region)" -ForegroundColor Cyan
    exit 0
}

# ------------------------------------------------------------------------------------------------------------
# Single-region check
# ------------------------------------------------------------------------------------------------------------
$Location = $Location.ToLowerInvariant().Replace(' ', '')
$validRegions = @(az account list-locations --query "[?metadata.regionType=='Physical'].name" -o tsv 2>$null)
if ($Location -match 'your|region|[<>]' -or ($validRegions.Count -and $validRegions -notcontains $Location)) {
    Write-Host "'$Location' is not an Azure region name." -ForegroundColor Red
    Write-Host 'Replace YOUR_REGION with a region marked BEST or OK by Step 0.1 (-FindRegion), written like in its Region column, for example: westus3, swedencentral, centralus.'
    exit 1
}
Write-Host "Subscription: $($account.name) ($script:sub)  Region: $Location`n"

# Registration first, so the rest of the report reflects the result.
$features = @($req.features)
$providerList = @($req.providers)
if ($Fix) { Invoke-Registration; Write-Host '' }

# 1. Permissions
$perms = Invoke-AzJson @('rest', '--method', 'get', '--url', "https://management.azure.com/subscriptions/$script:sub/providers/Microsoft.Authorization/permissions?api-version=2022-04-01")
$actions = @($perms.value | ForEach-Object { $_.actions })
$canWrite = $actions -contains '*'
$canAssign = ($actions | Where-Object { $_ -in '*', 'Microsoft.Authorization/*', 'Microsoft.Authorization/roleAssignments/write', 'Microsoft.Authorization/roleAssignments/*' }).Count -gt 0
if ($canWrite -and $canAssign) { Add-Result 'Permissions' 'PASS' 'Can deploy resources and create role assignments' }
elseif ($canWrite) { Add-Result 'Permissions' 'FAIL' 'Missing roleAssignments/write: add User Access Administrator (or Owner)' }
else { Add-Result 'Permissions' 'WARN' 'No subscription-wide write found; make sure you are Owner on the target resource group' }

# 2. VM sizes and quota
$skus = Get-RegionSkus $Location
$usage = Get-RegionUsage $Location
if ($skus.Count -eq 0) { Add-Result 'Region' 'FAIL' "$Location returned no VM sizes for this subscription. Run with -FindRegion" }
$checks = @(@{ Role = 'Host'; Var = 'HostVmSize'; Candidates = $hostCandidates; Param = 'hostVmSize' })
if (-not $SkipPhysicalServer) { $checks += @{ Role = 'Physical server'; Var = 'PhysicalServerVmSize'; Candidates = @($rc.physicalServerSizes); Param = 'physicalServerVmSize' } }
$needByFamily = @{}; $needTotal = 0
function Get-SizeProblem([string]$Size) {
    $i = Get-SizeInfo $skus $Size
    if (-not $i.Offered -or $i.Restricted) { return $i.Reason }
    $need = [int]$needByFamily[$i.Family] + $i.Vcpu
    $famFree = Get-FreeQuota $usage $i.Family
    if ($null -ne $famFree -and $famFree -lt $need) { return "quota: need $need vCPUs of $($i.Family), free $famFree" }
    return ''
}
foreach ($c in $checks) {
    $size = Get-Variable -Name $c.Var -ValueOnly
    $problem = Get-SizeProblem $size
    $note = ''
    # Size not given on the command line: pick the first lab size that works here instead of failing.
    if ($problem -and $PSBoundParameters.Keys -notcontains $c.Var) {
        $alt = Find-UsableSizes $skus $usage $c.Candidates 0 8
        $alt = @($alt | Where-Object { $_ -ne $size -and -not (Get-SizeProblem $_) })
        if ($alt.Count) { $note = " (default $size not usable here: $problem; picked automatically)"; $size = $alt[0]; $problem = '' }
    }
    if (-not $problem) {
        Set-Variable -Name $c.Var -Value $size
        $i = Get-SizeInfo $skus $size
        $needByFamily[$i.Family] = [int]$needByFamily[$i.Family] + $i.Vcpu
        $needTotal += $i.Vcpu
        Add-Result "$($c.Role) size $size" 'PASS' "Available; $($i.Family) free vCPUs: $(Get-FreeQuota $usage $i.Family)$note"
        continue
    }
    $alt = Find-UsableSizes $skus $usage $c.Candidates 0 4
    $hint = if ($alt.Count) { "Use $($c.Param) = $($alt -join ' or ')" } else { 'No listed size works here: run -FindRegion and pick another region, or request quota (docs/00b-regions-and-sizes.md)' }
    Add-Result "$($c.Role) size $size" 'FAIL' "$problem. $hint"
}
$regionalFree = Get-FreeQuota $usage 'cores'
$targetVcpu = 0
foreach ($t in $rc.targetVmSizes) { $targetVcpu += (Get-SizeInfo $skus $t.size).Vcpu * [int]$t.count }
if ($null -ne $regionalFree) {
    $status = if ($regionalFree -ge ($needTotal + $targetVcpu)) { 'PASS' } elseif ($regionalFree -ge $needTotal) { 'WARN' } else { 'FAIL' }
    Add-Result 'Quota total regional vCPUs' $status "Need $needTotal to deploy, +$targetVcpu later for wave targets (AKS, replication appliance); free $regionalFree"
}

# 3. Catalyst project region
$providers = Get-ProviderIndex
$migrate = $providers['microsoft.migrate']
$projectRegions = @($migrate.resourceTypes | Where-Object { $_.resourceType -eq 'migrateprojects' } | ForEach-Object { $_.locations } |
    ForEach-Object { $_.ToLowerInvariant().Replace(' ', '') })
if (-not $projectRegions) { Add-Result 'Catalyst project region' 'WARN' 'Could not read Microsoft.Migrate regions' }
elseif ($projectRegions -contains $Location) { Add-Result 'Catalyst project region' 'PASS' "Project is created in $Location" }
else { Add-Result 'Catalyst project region' 'PASS' "$Location does not host projects; the template places it in Central US automatically (metadata only)" }

# 4. Providers and feature flags
$missingReq = @($providerList | Where-Object { $RequiredGroups -contains $_.group -and $providers[$_.namespace.ToLowerInvariant()].registrationState -ne 'Registered' } | ForEach-Object { $_.namespace })
$missingOpt = @($providerList | Where-Object { $RequiredGroups -notcontains $_.group -and $providers[$_.namespace.ToLowerInvariant()].registrationState -ne 'Registered' } | ForEach-Object { $_.namespace })
$fixHint = if ($Fix) { 'Registration can take a few minutes: re-run in 5 minutes' } else { 'Re-run with -Fix' }
if ($missingReq.Count -eq 0) { Add-Result 'Resource providers (deploy + Catalyst)' 'PASS' 'All registered' }
else { Add-Result 'Resource providers (deploy + Catalyst)' 'FAIL' "Not registered: $($missingReq -join ', '). $fixHint" }
if ($missingOpt.Count -eq 0) { Add-Result 'Resource providers (waves + Foundry)' 'PASS' 'All registered' }
else { Add-Result 'Resource providers (waves + Foundry)' 'WARN' "Not registered yet (needed later): $($missingOpt -join ', '). $fixHint" }
foreach ($f in $features) {
    $id = "$($f.namespace)/$($f.name)"
    $state = Get-FeatureState $f.namespace $f.name
    if ($state -eq 'Registered') { Add-Result "Feature $($f.name)" 'PASS' 'Registered' }
    elseif ($state -in 'Pending', 'Registering') { Add-Result "Feature $($f.name)" 'FAIL' "$state. Approval can take from minutes to a few hours; re-run with -Fix until Registered (it then re-registers $($f.namespace))" }
    elseif ($Fix) { Add-Result "Feature $($f.name)" 'WARN' "Could not register ($state). Only required on internal/MCAPS subscriptions; if the deployment fails with SubscriptionNotRegisteredForFeature see docs/99-troubleshooting.md" }
    else { Add-Result "Feature $($f.name)" 'FAIL' "$state. $($f.why) Re-run with -Fix" }
}

# 5. Migration-wave targets in the same region (deployed later; warnings only)
$blocked = @()
foreach ($t in $rc.targetVmSizes) {
    $i = Get-SizeInfo $skus $t.size
    if (-not $i.Offered -or $i.Restricted) { $blocked += "$($t.why): $($t.size) $($i.Reason)" }
}
foreach ($t in $rc.resourceTypes) {
    if ((Test-ResourceTypeInRegion $providers $t.namespace $t.type $Location) -eq $false) { $blocked += "$($t.why): not offered in $Location" }
}
$pgIssue = Get-PostgresRestriction $Location
if ($pgIssue) { $blocked += "PostgreSQL flexible server (Wave 1): $pgIssue" }
$miIssue = Get-SqlMiRestriction $Location
if ($miIssue) { $blocked += "SQL Managed Instance (Wave 2): $miIssue" }
if ($blocked.Count -eq 0) { Add-Result 'Wave targets in this region' 'PASS' 'AKS, App Service, Container Apps, SQL MI, PostgreSQL, Storage Mover and DMS can all be created here' }
else { Add-Result 'Wave targets in this region' 'WARN' ("The lab deploys, but these waves will be blocked here: " + ($blocked -join ' | ') + '. Run -FindRegion for a region where all are available') }

# 6. Resource group region
if ($ResourceGroup) {
    $rg = Invoke-AzJson @('group', 'show', '-n', $ResourceGroup, '--subscription', $script:sub)
    if (-not $rg) { Add-Result 'Resource group' 'PASS' "$ResourceGroup does not exist yet; create it in $Location" }
    elseif ($rg.location -eq $Location) { Add-Result 'Resource group' 'PASS' "$ResourceGroup is in $Location" }
    else { Add-Result 'Resource group' 'FAIL' "$ResourceGroup is in $($rg.location): the lab would deploy there. Use a new RG in $Location (or set the 'location' parameter)" }
}

$results | Format-Table -AutoSize -Wrap | Out-Host
$failed = @($results | Where-Object Status -eq 'FAIL')
if ($failed.Count -gt 0) { Write-Host "NOT READY: fix the $($failed.Count) FAIL item(s) above before deploying. 'Pending' feature flags just need time: wait 10-15 minutes and run the same command again." -ForegroundColor Red; exit 1 }
$physNote = if ($SkipPhysicalServer) { ' and deployPhysicalServer = false' } else { ", physicalServerVmSize = $PhysicalServerVmSize" }
Write-Host "READY: click Deploy to Azure, create a NEW resource group in $Location, and pick hostVmSize = $HostVmSize$physNote." -ForegroundColor Green