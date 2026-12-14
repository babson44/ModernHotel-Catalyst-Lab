#Requires -Version 5.1
<#
.SYNOPSIS
  Creates (or removes) the Azure targets for one migration wave of the ModernHotel Catalyst Lab, and prints the
  values you paste into Catalyst (Execute > Waves > Configure parameters) and the next guide to follow.

.DESCRIPTION
  Run from your own PC or Azure Cloud Shell (PowerShell), in a clone of the repo, after `az login`.
  The app-centric wave plan (docs/05-wave-planning.md):

    Wave 0  Pilot         hotel-files  -> Azure Files (Storage Mover)          inside the Catalyst wave
    Wave 1  Loyalty       hotel-pg     -> PostgreSQL flexible server           outside the plan, then approve
                          hotel-java   -> Azure Container Apps
    Wave 2  Core booking  hotel-sql    -> SQL Managed Instance (DMS offline)   inside the Catalyst wave
                          hotel-svc    -> AKS, hotel-web -> App Service        outside the plan, then approve
    Wave 3  Rehost        hotel-legacy-phys -> Azure VM (agent-based)          inside the Catalyst wave (optional)

  What each wave creates (all in the lab resource group, names keyed by -NamePrefix):
    0  targets/storage-files.bicep + targets/migration-vault.bicep (SMB credentials) + the Storage Mover agent VM
       on the Hyper-V host (scripts/host/New-StorageMoverAgent.ps1 via Run Command). Grants the Catalyst project
       identity Contributor on the resource group.                                              ~ $10/month
    1  acr + aca + postgres-flex (password auth on; admin password saved in the migration vault). ~ $25/month
    2  sql-migration (backup storage + DMS) + sqlmi + acr + aks + appservice.                   ~ $1,100/month
       SQL MI takes 1-6 hours the first time; the script starts it without waiting.
    3  replication-appliance (Azure VM in the "on-prem" network) and starts hotel-legacy-phys.  ~ $280/month

  -Remove deletes what the wave created (the shared container registry and migration vault are only removed
  with -Wave All).

.EXAMPLE
  ./scripts/Deploy-WaveTargets.ps1 -Wave 0 -ResourceGroup rg-mhcat-lab
.EXAMPLE
  ./scripts/Deploy-WaveTargets.ps1 -Wave 2 -ResourceGroup rg-mhcat-lab -Subscription <sub-id> -Yes
.EXAMPLE
  ./scripts/Deploy-WaveTargets.ps1 -Wave All -ResourceGroup rg-mhcat-lab -Remove
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet('0', '1', '2', '3', 'All')][string]$Wave,
    [Parameter(Mandatory)][string]$ResourceGroup,
    [string]$Subscription,
    [ValidateLength(1, 8)][string]$NamePrefix = 'mhcat',
    [switch]$Remove,
    [switch]$Yes,
    # Lab admin password (the one you typed in the deploy form). Asked for only when a wave needs it (0 and 3).
    [securestring]$LabPassword,
    # Wave 0: skip creating the Storage Mover agent VM on the Hyper-V host.
    [switch]$SkipAgentVm,
    # Wave 1: Entra-only PostgreSQL (no password sign-in). The legacy loyalty app needs password auth, so off by default.
    [switch]$PostgresEntraOnly,
    # Wave 2: App Service plan type for hotel-web (docs/08).
    [ValidateSet('Standard', 'ManagedInstance')][string]$AppServicePlanMode = 'Standard'
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$targets = Join-Path $repoRoot 'targets'
$hostVm = "vm-$NamePrefix-hv"
$physVm = 'hotel-legacy-phys'
$subArgs = @(); if ($Subscription) { $subArgs = @('--subscription', $Subscription) }

function Write-Step([string]$m) { Write-Host "`n==> $m" -ForegroundColor Cyan }
function Write-Note([string]$m) { Write-Host "    $m" -ForegroundColor DarkGray }

# Plain functions (no param block) so az options like -n / -g pass straight through in $args.
function Invoke-Az {
    $out = & az @args @subArgs --only-show-errors 2>&1
    if ($LASTEXITCODE -ne 0) { throw "az $($args[0..2] -join ' ') failed:`n$($out -join "`n")" }
    return ($out | Where-Object { $_ -is [string] }) -join "`n"
}

function Test-AzOk {
    & az @args @subArgs --only-show-errors -o none 2>$null
    return ($LASTEXITCODE -eq 0)
}

function ConvertTo-PlainText([securestring]$s) {
    $b = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($s)
    try { [Runtime.InteropServices.Marshal]::PtrToStringBSTR($b) } finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($b) }
}

function Get-LabPasswordPlain {
    if (-not $script:LabPassword) { $script:LabPassword = Read-Host 'Lab admin password (the one you typed in the deploy form)' -AsSecureString }
    ConvertTo-PlainText $script:LabPassword
}

function New-RandomPassword([int]$Length = 24) {
    $sets = 'ABCDEFGHJKLMNPQRSTUVWXYZ', 'abcdefghijkmnopqrstuvwxyz', '23456789', '!#%+-=_'
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    $bytes = New-Object byte[] $Length
    $rng.GetBytes($bytes)
    $all = -join $sets
    $chars = for ($i = 0; $i -lt $Length; $i++) { $all[$bytes[$i] % $all.Length] }
    for ($i = 0; $i -lt $sets.Count; $i++) { $chars[$i] = $sets[$i][$bytes[$i] % $sets[$i].Length] }
    -join $chars
}

function Register-Providers([string[]]$Namespaces) {
    foreach ($ns in $Namespaces) {
        $state = Invoke-Az provider show -n $ns --query registrationState -o tsv
        if ($state -ne 'Registered') {
            Write-Note "Registering resource provider $ns (one-off, takes a minute or two)"
            Invoke-Az provider register -n $ns --wait | Out-Null
        }
    }
}

function Invoke-Template {
    param([string]$Module, [hashtable]$Parameters = @{}, [switch]$NoWait)
    $file = Join-Path $targets "$Module.bicep"
    $name = "$NamePrefix-$Module"
    $p = @{ namePrefix = @{ value = $NamePrefix } }
    foreach ($k in $Parameters.Keys) { $p[$k] = @{ value = $Parameters[$k] } }
    $tmp = Join-Path ([IO.Path]::GetTempPath()) ("wave-{0}.parameters.json" -f [guid]::NewGuid())
    try {
        @{ '$schema' = 'https://schema.management.azure.com/schemas/2019-04-01/deploymentParameters.json#'; contentVersion = '1.0.0.0'; parameters = $p } |
            ConvertTo-Json -Depth 20 | Set-Content -Path $tmp -Encoding UTF8
        Write-Note "Deploying $Module (deployment '$name')"
        if ($NoWait) {
            Invoke-Az deployment group create -g $ResourceGroup -n $name -f $file -p "@$tmp" --no-wait | Out-Null
            return @{}
        }
        $json = Invoke-Az deployment group create -g $ResourceGroup -n $name -f $file -p "@$tmp" --query properties.outputs -o json
    }
    finally { Remove-Item $tmp -Force -ErrorAction SilentlyContinue }
    $o = @{}
    if ($json) { ($json | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $o[$_.Name] = $_.Value.value } }
    return $o
}

function Remove-Template([string]$Module) {
    $name = "$NamePrefix-$Module"
    if (-not (Test-AzOk deployment group show -g $ResourceGroup -n $name)) { Write-Note "$Module : nothing to remove"; return }
    $ids = @((Invoke-Az deployment group show -g $ResourceGroup -n $name --query 'properties.outputResources[].id' -o tsv) -split "`n" | Where-Object { $_ })
    # Top-level resources only (one provider segment, Namespace/type/name); child resources go with their parent.
    $top = $ids | Where-Object { ([regex]::Matches($_, '/providers/')).Count -eq 1 -and (($_ -split '/providers/')[1] -split '/').Count -eq 3 }
    $links = $ids | Where-Object { $_ -match '/privateDnsZones/[^/]+/virtualNetworkLinks/' }
    foreach ($id in @($links) + @($top)) {
        if (-not $id) { continue }
        Write-Note "Deleting $(($id -split '/')[-1]) ($((($id -split '/providers/')[1] -split '/')[0..1] -join '/'))"
        & az resource delete --ids $id --only-show-errors 2>$null | Out-Null
        if ($LASTEXITCODE -ne 0) { Write-Warning "Could not delete $id (it may already be gone, or still be in use)." }
    }
    & az deployment group delete -g $ResourceGroup -n $name @subArgs --only-show-errors 2>$null | Out-Null
}

function Get-Me {
    $id = & az ad signed-in-user show --query id -o tsv --only-show-errors 2>$null
    $upn = & az ad signed-in-user show --query userPrincipalName -o tsv --only-show-errors 2>$null
    if (-not $id) { throw 'This wave needs your Entra user (az ad signed-in-user show). Sign in with `az login` as a user, not a service principal.' }
    @{ Id = $id.Trim(); Upn = $upn.Trim() }
}

function Get-ProjectPrincipalId {
    $pid_ = Invoke-Az resource list -g $ResourceGroup --resource-type Microsoft.Migrate/migrateprojects --query '[0].identity.principalId' -o tsv
    if (-not $pid_) { Write-Warning 'No Catalyst project with a managed identity found in this resource group yet. Create the project (docs/02) and re-run.' }
    $pid_
}

function Grant-ProjectContributor([string]$PrincipalId) {
    if (-not $PrincipalId) { return }
    $scope = Invoke-Az group show -n $ResourceGroup --query id -o tsv
    $has = Invoke-Az role assignment list --scope $scope --role Contributor --query "[?principalId=='$PrincipalId'] | length(@)" -o tsv
    if ($has -eq '0') {
        Write-Note 'Granting the Catalyst project identity Contributor on the resource group (wave execution needs it)'
        Invoke-Az role assignment create --assignee-object-id $PrincipalId --assignee-principal-type ServicePrincipal --role Contributor --scope $scope | Out-Null
    }
}

function Start-HostVm {
    $state = Invoke-Az vm get-instance-view -g $ResourceGroup -n $hostVm --query "instanceView.statuses[?starts_with(code,'PowerState/')].code | [0]" -o tsv
    if ($state -ne 'PowerState/running') {
        Write-Note "Starting $hostVm (it was $state; auto-shutdown deallocates it every evening). Waiting 4 minutes for the nested servers."
        Invoke-Az vm start -g $ResourceGroup -n $hostVm | Out-Null
        Start-Sleep -Seconds 240
    }
}

function Invoke-HostScript([string]$ScriptPath, [string]$Arguments = '') {
    $body = Get-Content -Path $ScriptPath -Raw
    if ($Arguments) { $body = "& {`n$body`n} $Arguments" }
    $tmp = Join-Path ([IO.Path]::GetTempPath()) ("wave-host-{0}.ps1" -f [guid]::NewGuid())
    Set-Content -Path $tmp -Value $body -Encoding UTF8
    try {
        $msg = Invoke-Az vm run-command invoke -g $ResourceGroup -n $hostVm --command-id RunPowerShellScript --scripts "@$tmp" --query 'value[].message' -o tsv
        $msg -split "`n" | ForEach-Object { Write-Note $_ }
    }
    finally { Remove-Item $tmp -Force -ErrorAction SilentlyContinue }
}

function Confirm-Cost([string]$What) {
    Write-Host "`n$What" -ForegroundColor Yellow
    if ($Yes) { return }
    $a = Read-Host 'Continue? (y/N)'
    if ($a -notmatch '^(y|yes)$') { Write-Host 'Cancelled.'; exit 1 }
}

function Show-Values([string]$Title, [System.Collections.Specialized.OrderedDictionary]$Values) {
    Write-Host "`n---- $Title ----" -ForegroundColor Green
    $w = ($Values.Keys | Measure-Object -Property Length -Maximum).Maximum
    foreach ($k in $Values.Keys) { Write-Host ("  {0}  {1}" -f $k.PadRight($w), $Values[$k]) }
}

# ---------------------------------------------------------------------------------------------------------------
& az account show -o none 2>$null
if ($LASTEXITCODE -ne 0) { throw 'Run `az login` first.' }
if (-not (Test-AzOk group show -n $ResourceGroup)) { throw "Resource group '$ResourceGroup' not found (check -Subscription)." }
$subId = Invoke-Az account show --query id -o tsv
Write-Host "Subscription $subId  |  Resource group $ResourceGroup  |  Prefix $NamePrefix" -ForegroundColor DarkCyan

# ------------------------------------------------- Remove --------------------------------------------------------
if ($Remove) {
    $waves = if ($Wave -eq 'All') { '3', '2', '1', '0' } else { , $Wave }
    Confirm-Cost "This deletes the Azure targets of wave(s) $($waves -join ', ') in $ResourceGroup. Migrated data in them is lost."
    foreach ($w in $waves) {
        Write-Step "Removing wave $w targets"
        switch ($w) {
            '0' {
                $mover = "/subscriptions/$subId/resourceGroups/$ResourceGroup/providers/Microsoft.StorageMover/storageMovers/smover-$NamePrefix"
                $agents = & az rest --method get --url "$mover/agents?api-version=2024-07-01" --query 'value[].id' -o tsv 2>$null
                foreach ($a in ($agents -split "`n" | Where-Object { $_ })) { Write-Note "Unregistering agent $(($a -split '/')[-1])"; & az rest --method delete --url "$a`?api-version=2024-07-01" 2>$null | Out-Null }
                Remove-Template 'storage-files'
                if (-not $SkipAgentVm -and (Test-AzOk vm show -g $ResourceGroup -n $hostVm)) {
                    Start-HostVm
                    Invoke-HostScript (Join-Path $PSScriptRoot 'host\New-StorageMoverAgent.ps1') '-Remove'
                }
            }
            '1' { Remove-Template 'postgres-flex'; Remove-Template 'aca' }
            '2' { Remove-Template 'appservice'; Remove-Template 'aks'; Remove-Template 'sql-migration'; Remove-Template 'sqlmi' }
            '3' { Remove-Template 'replication-appliance' }
        }
    }
    if ($Wave -eq 'All') {
        Remove-Template 'acr'
        $kv = & az deployment group show -g $ResourceGroup -n "$NamePrefix-migration-vault" @subArgs --query properties.outputs.vaultName.value -o tsv 2>$null
        Remove-Template 'migration-vault'
        if ($kv) { Write-Note "Purging soft-deleted vault $kv"; & az keyvault purge -n $kv @subArgs --only-show-errors 2>$null | Out-Null }
    }
    Write-Host "`nDone. Check the resource group in the portal for anything left over." -ForegroundColor Green
    return
}

# ------------------------------------------------- Deploy --------------------------------------------------------
if ($Wave -eq 'All') { throw 'Deploy one wave at a time (-Wave 0, 1, 2 or 3). -Wave All is only for -Remove.' }

switch ($Wave) {
    '0' {
        Confirm-Cost @'
Wave 0 (Pilot): hotel-files -> Azure Files with Azure Storage Mover.
Creates: storage account + 'hoteldocs' share, Storage Mover (+ project), a small Key Vault for the SMB credentials,
and a Storage Mover agent VM (4 vCPU / 8 GB) on the Hyper-V host. Rough cost ~ $10/month (the agent runs on the host).
'@
        Register-Providers 'Microsoft.Storage', 'Microsoft.StorageMover', 'Microsoft.KeyVault'
        Write-Step 'Storage account, file share and Storage Mover'
        $sf = Invoke-Template 'storage-files'

        Write-Step 'Migration credentials vault (SMB user name + password for \\hotel-files\HotelDocs)'
        $me = Get-Me
        $projectPid = Get-ProjectPrincipalId
        $readers = @(); if ($projectPid) { $readers = @($projectPid) }
        $kvOut = Invoke-Template 'migration-vault' @{
            secrets                  = @{ 'hotelfiles-smb-username' = 'labadmin'; 'hotelfiles-smb-password' = (Get-LabPasswordPlain) }
            secretOfficerPrincipalIds = @($me.Id)
            secretReaderPrincipalIds = $readers
        }

        Write-Step 'Catalyst project permissions'
        Grant-ProjectContributor $projectPid

        if (-not $SkipAgentVm) {
            Write-Step "Storage Mover agent VM on $hostVm (downloads ~2 GB the first time; 10-20 minutes)"
            Start-HostVm
            Invoke-HostScript (Join-Path $PSScriptRoot 'host\New-StorageMoverAgent.ps1')
        }

        $v = [ordered]@{
            'Storage Mover region (for agent registration)' = $sf.storageMoverLocation
            'Storage Mover name'                            = $sf.storageMoverName
            'storageMoverArmId'                             = $sf.storageMoverId
            'agentNames'                                    = 'sm-agent01'
            'Source host / share'                           = 'hotel-files.modernhotel.lab (or 192.168.10.16) / HotelDocs'
            'Source user name secret'                       = "$($kvOut.vaultUri)secrets/hotelfiles-smb-username"
            'Source password secret'                        = "$($kvOut.vaultUri)secrets/hotelfiles-smb-password"
            'Target storage account / share'                = "$($sf.storageAccountName) / $($sf.fileShareName)"
            'Target storage account ID'                     = $sf.storageAccountId
        }
        Show-Values 'Wave 0 values for Catalyst > Execute > Waves > Wave 0 > Configure parameters' $v
        Write-Host @"

Next:
  1. Register the agent: on the Hyper-V host run  ssh admin@<agent IP printed above>  (first sign-in is admin/admin; you must
     change it), choose '4) Register' and enter region $($sf.storageMoverLocation), subscription $subId,
     resource group $ResourceGroup, Storage Mover $($sf.storageMoverName), agent name sm-agent01.
  2. Follow docs/05b-execute-waves.md (Wave 0), or docs/12-files-to-azure-files.md to migrate without Catalyst.
"@
    }

    '1' {
        Confirm-Cost @'
Wave 1 (Loyalty): hotel-pg -> Azure Database for PostgreSQL flexible server, hotel-java -> Azure Container Apps.
Creates: container registry (shared with wave 2), Container Apps environment, PostgreSQL flexible server (B1ms) with a
private endpoint. Rough cost ~ $25/month plus Container Apps consumption.
'@
        Register-Providers 'Microsoft.ContainerRegistry', 'Microsoft.App', 'Microsoft.OperationalInsights', 'Microsoft.DBforPostgreSQL', 'Microsoft.Network', 'Microsoft.KeyVault'
        $me = Get-Me
        Write-Step 'Container registry and Container Apps environment'
        $acr = Invoke-Template 'acr'
        $aca = Invoke-Template 'aca' @{ acrName = $acr.acrName }

        Write-Step 'PostgreSQL flexible server'
        $pgParams = @{ entraAdminName = $me.Upn; entraAdminObjectId = $me.Id }
        $pgPassword = $null
        if (-not $PostgresEntraOnly) {
            $existingPw = $null
            $kvName = & az deployment group show -g $ResourceGroup -n "$NamePrefix-migration-vault" @subArgs --query properties.outputs.vaultName.value -o tsv 2>$null
            if ($kvName) { $existingPw = & az keyvault secret show --vault-name $kvName -n pg-admin-password --query value -o tsv @subArgs 2>$null }
            $pgPassword = if ($existingPw) { $existingPw.Trim() } else { New-RandomPassword }
            $pgParams.enablePasswordAuth = $true
            $pgParams.administratorLoginPassword = $pgPassword
        }
        $pg = Invoke-Template 'postgres-flex' $pgParams
        $kvOut = $null
        if ($pgPassword) {
            $kvOut = Invoke-Template 'migration-vault' @{ secrets = @{ 'pg-admin-password' = $pgPassword }; secretOfficerPrincipalIds = @($me.Id) }
        }

        $v = [ordered]@{
            'PostgreSQL server'           = $pg.postgresServerName
            'PostgreSQL FQDN (private)'   = $pg.postgresFqdn
            'Entra admin'                 = $me.Upn
            'Password admin login'        = $(if ($pgPassword) { 'pgadmin' } else { '(disabled: Entra-only)' })
            'Password admin secret'       = $(if ($kvOut) { "az keyvault secret show --vault-name $($kvOut.vaultName) -n pg-admin-password --query value -o tsv" } else { '-' })
            'Container registry'          = $acr.acrLoginServer
            'Container Apps environment'  = $aca.environmentName
        }
        Show-Values 'Wave 1 targets' $v
        Write-Host @"

Next (these workloads run OUTSIDE the Catalyst execution plan; afterwards approve 'Mark unsupported workloads as
migrated outside the Execution Plan' in Wave 1):
  1. Migrate the loyalty database: docs/11-postgres-assessment.md (pg_dump/pg_restore from the host).
  2. Containerize and deploy the loyalty service: docs/10-java-to-aca.md
     (shortcut: ./scripts/Deploy-ModernApps.ps1 -ResourceGroup $ResourceGroup -App loyalty).
  3. Walkthrough: docs/05b-execute-waves.md (Wave 1).
"@
    }

    '2' {
        $me = Get-Me
        $miName = Invoke-Az sql mi list -g $ResourceGroup --query "[?starts_with(name,'sqlmi-$NamePrefix')].name | [0]" -o tsv
        $miExists = [bool]$miName
        Confirm-Cost @"
Wave 2 (Core booking): hotel-sql -> SQL Managed Instance (DMS offline), hotel-svc -> AKS, hotel-web -> App Service.
Creates: SQL Managed Instance GP 4 vCore$(if ($miExists) { ' (already exists, kept)' } else { ' (1-6 hours to create)' }), backup storage
account + Database Migration Service, container registry, AKS (2 x D4s_v5), App Service ($AppServicePlanMode).
Rough cost ~ `$1,100/month while it exists (SQL MI ~ `$750, AKS ~ `$280, App Service ~ `$75). Delete it when you are done:
  ./scripts/Deploy-WaveTargets.ps1 -Wave 2 -ResourceGroup $ResourceGroup -Remove
"@
        Register-Providers 'Microsoft.Sql', 'Microsoft.DataMigration', 'Microsoft.Storage', 'Microsoft.ContainerRegistry', 'Microsoft.ContainerService', 'Microsoft.Web', 'Microsoft.Insights', 'Microsoft.OperationalInsights'

        Write-Step 'SQL Managed Instance (started in the background)'
        if (-not $miExists) { Invoke-Template 'sqlmi' @{ entraAdminLogin = $me.Upn; entraAdminObjectId = $me.Id } -NoWait | Out-Null }
        else { Write-Note "$miName already exists" }

        Write-Step 'Backup storage (hoteldb-backups) and Database Migration Service'
        $sm = Invoke-Template 'sql-migration'
        Write-Step 'Container registry, AKS and App Service'
        $acr = Invoke-Template 'acr'
        $aks = Invoke-Template 'aks' @{ acrName = $acr.acrName }
        $web = Invoke-Template 'appservice' @{ planMode = $AppServicePlanMode; netFrameworkVersion = 'v4.0' }

        $v = [ordered]@{
            'SQL MI (Entra admin = you)'  = "check: az sql mi list -g $ResourceGroup --query `"[].{name:name,state:state}`" -o table"
            'Backup storage / container'  = "$($sm.backupStorageAccountName) / $($sm.backupContainerName)"
            'Database Migration Service'  = $sm.dmsName
            'AKS cluster'                 = $aks.aksName
            'Container registry'          = $acr.acrLoginServer
            'Web app'                     = $web.webAppUrl
        }
        Show-Values 'Wave 2 targets' $v
        Write-Host @"

Next:
  1. Wait until SQL MI state is 'Ready' (the command above). Then follow docs/05b-execute-waves.md (Wave 2):
     back up HotelDb to the 'hoteldb-backups' container and configure the wave's SQL step (DMS offline).
     Manual alternative: docs/07-sql-to-sqlmi.md.
  2. hotel-svc -> AKS (docs/09) and hotel-web -> App Service (docs/08) run OUTSIDE the plan
     (shortcut: ./scripts/Deploy-ModernApps.ps1 -ResourceGroup $ResourceGroup -App api / web).
"@
    }

    '3' {
        Confirm-Cost @'
Wave 3 (Rehost, optional): hotel-legacy-phys -> Azure VM with agent-based replication.
Creates: the replication appliance VM (D8s_v5, 620 GB cache disk) in the "on-prem" network and starts hotel-legacy-phys.
Rough cost ~ $280/month while running (auto-shutdown 19:00 UTC).
'@
        Register-Providers 'Microsoft.Compute', 'Microsoft.Network'
        Write-Step 'Replication appliance'
        $ra = Invoke-Template 'replication-appliance' @{ adminPassword = (Get-LabPasswordPlain) }
        if (Test-AzOk vm show -g $ResourceGroup -n $physVm) { Write-Note "Starting $physVm"; Invoke-Az vm start -g $ResourceGroup -n $physVm | Out-Null }
        $v = [ordered]@{
            'Replication appliance VM' = $ra.replicationApplianceVmName
            'Private IP'               = $ra.replicationAppliancePrivateIp
            'Sign-in'                  = 'labadmin + lab password (Bastion)'
            'Source server'            = "$physVm (agent-based / physical)"
        }
        Show-Values 'Wave 3 targets' $v
        Write-Host @"

Next: docs/06b-agent-based-physical.md to set up the appliance and the Mobility agent, then docs/05b-execute-waves.md
(Wave 3) for replication settings, target IP and post-migration script steps.
"@
    }
}
