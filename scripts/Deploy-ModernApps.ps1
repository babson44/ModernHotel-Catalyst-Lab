#Requires -Version 5.1
<#
.SYNOPSIS
  Shortcut track: deploys ready-made modernized ModernHotel apps to the optional Azure targets with one command per
  app, without doing the GitHub Copilot code modernization yourself.

.DESCRIPTION
  Run from your own PC or Azure Cloud Shell (PowerShell 7 or Windows PowerShell 5.1), in a clone of the repo, after
  `az login`, once the matching targets exist (./scripts/Deploy-WaveTargets.ps1 or the targets/*.bicep files).
  No kubectl, Docker or network line of sight to the private resources is needed: images are built in the cloud with
  ACR Tasks (az acr build) and Kubernetes is driven through `az aks command invoke`.

    -App api      app/modern ModernHotel.API (.NET 10 REST API, replaces the WCF hotel-svc)  -> AKS     (docs/09)
                  Image built in ACR, pods use workload identity (no password) to reach SQL Managed Instance.
                  Data: a NEW database (default ModernHotelDb) that EF Core creates and seeds on startup. The migrated
                  legacy HotelDb is left untouched (its schema is not the EF Core model - see docs/09).
                  Exposed on an internal load balancer (private IP in snet-aks).
    -App web      app/modern ModernHotel.Web (.NET 10 MVC front end)                          -> App Service (docs/08)
                  Switches the existing web app to .NET 10, sets HotelApi__BaseUrl to the API's internal IP (reached
                  through the web app's VNet integration) and zip-deploys it.
    -App loyalty  the UNCHANGED legacy loyalty.war (Java 8, Spring Boot 2.7, Tomcat 9)         -> Container Apps (docs/10)
                  Lift-and-containerize only (app/legacy-java/Dockerfile.aca). PostgreSQL password login; the
                  password is a Key Vault reference resolved by Container Apps, never read by this script.
    -App all      api, then web, then loyalty.

  Every step is idempotent: re-run the same command to fix or update a deployment. The script never writes or
  prints secrets.

  Targets needed (all in -ResourceGroup, names keyed by -NamePrefix):
    api      targets/acr.bicep, targets/aks.bicep (with acrName), targets/sqlmi.bicep        (Deploy-WaveTargets -Wave 2)
    web      targets/appservice.bicep (Standard plan = VNet integration) + the api above     (Deploy-WaveTargets -Wave 2)
    loyalty  targets/acr.bicep, targets/aca.bicep, targets/postgres-flex.bicep with password auth, and the migration
             vault (targets/migration-vault.bicep) holding secret pg-admin-password           (Deploy-WaveTargets -Wave 1)

.PARAMETER ResourceGroup
  Lab resource group that holds the targets.
.PARAMETER App
  web, api, loyalty or all.
.PARAMETER Subscription
  Subscription name or ID (passed as --subscription to every az call). Default: the current az account.
.PARAMETER NamePrefix
  The namePrefix used for the targets (default mhcat).
.PARAMETER ApiBaseUrl
  web only: URL of the API, e.g. http://10.20.8.50/ . Default: the internal IP of the hotel-api service on AKS.
.PARAMETER SqlDatabaseName
  api only: database the API uses on SQL MI (created if missing). Default ModernHotelDb.
.PARAMETER KeyVaultName
  loyalty only: Key Vault holding the PostgreSQL admin password. Default: the migration vault (kv<prefix>mig...).
.PARAMETER PostgresPasswordSecretName
  loyalty only: secret name in that vault. Default pg-admin-password (written by Deploy-WaveTargets -Wave 1).
.PARAMETER LoyaltyAppName
  loyalty only: Container App name. Default loyalty-legacy (doc 10's Copilot path uses "loyalty").
.PARAMETER ImageTag
  Image tag for api/loyalty. Default: a UTC timestamp, so every run rolls out a fresh image.
.PARAMETER UseRelease
  web only: deploy the release asset modern-hotel-web.zip instead of building with the local .NET 10 SDK
  (used automatically when the .NET 10 SDK is not installed).
.PARAMETER ReleaseRepo
  GitHub repo for -UseRelease. Default babson44/ModernHotel-Catalyst-Lab.
.PARAMETER ReleaseTag
  Release tag for -UseRelease, e.g. v0.1.7. Default latest.

.EXAMPLE
  ./scripts/Deploy-ModernApps.ps1 -ResourceGroup rg-mhcat-lab -App api
.EXAMPLE
  ./scripts/Deploy-ModernApps.ps1 -ResourceGroup rg-mhcat-lab -App web
.EXAMPLE
  ./scripts/Deploy-ModernApps.ps1 -ResourceGroup rg-mhcat-lab -App loyalty -Subscription <sub-id>
.EXAMPLE
  ./scripts/Deploy-ModernApps.ps1 -ResourceGroup rg-mhcat-lab -App all
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$ResourceGroup,
    [Parameter(Mandatory)][ValidateSet('web', 'api', 'loyalty', 'all')][string]$App,
    [string]$Subscription,
    [ValidateLength(1, 8)][string]$NamePrefix = 'mhcat',
    [string]$ApiBaseUrl,
    [ValidatePattern('^[A-Za-z0-9_]+$')][string]$SqlDatabaseName = 'ModernHotelDb',
    [string]$KeyVaultName,
    [string]$PostgresPasswordSecretName = 'pg-admin-password',
    [ValidatePattern('^[a-z][a-z0-9-]{0,30}[a-z0-9]$')][string]$LoyaltyAppName = 'loyalty-legacy',
    [ValidatePattern('^[A-Za-z0-9_.-]+$')][string]$ImageTag,
    [switch]$UseRelease,
    [string]$ReleaseRepo = 'babson44/ModernHotel-Catalyst-Lab',
    [string]$ReleaseTag = 'latest'
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$repoRoot = Split-Path -Parent $PSScriptRoot
$subArgs = @(); if ($Subscription) { $subArgs = @('--subscription', $Subscription) }
if (-not $ImageTag) { $ImageTag = (Get-Date).ToUniversalTime().ToString('yyyyMMdd-HHmmss') }
$aksName = "aks-$NamePrefix"
$apiIdentityName = "id-$NamePrefix-hotel-api"
$k8sNamespace = 'hotel'
$k8sServiceAccount = 'hotel-api'
$script:lastAzError = ''
$script:apiUrl = $null
$script:me = $null
$results = New-Object System.Collections.Generic.List[object]

function Write-Step([string]$m) { Write-Host "`n==> $m" -ForegroundColor Cyan }
function Write-Note([string]$m) { Write-Host "    $m" -ForegroundColor DarkGray }
function Write-Ok([string]$m) { Write-Host "    OK  $m" -ForegroundColor Green }

# ---------------------------------------------------------------------------------------------------------------
# az helpers. Plain functions (no param block) so az options like -n / -g pass straight through in $args.
# stderr is captured separately so Windows PowerShell 5.1 does not turn az warnings into terminating errors.
function Invoke-AzCore([bool]$UseSub, [bool]$Throw, [object[]]$AzArgs) {
    $all = @($AzArgs)
    if ($UseSub) { $all += $subArgs }
    $all += '--only-show-errors'
    $eap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try { $out = & az @all 2>&1 } finally { $ErrorActionPreference = $eap }
    $code = $LASTEXITCODE
    $text = (@($out) | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] } | ForEach-Object { "$_" }) -join "`n"
    if ($code -ne 0) {
        $script:lastAzError = (@($out) | ForEach-Object { "$_" }) -join "`n"
        if ($Throw) { throw "az $((@($AzArgs) | Select-Object -First 3) -join ' ') failed (exit $code):`n$($script:lastAzError)" }
        return $null
    }
    return $text
}
function Invoke-Az { Invoke-AzCore $true $true $args }
function Invoke-AzTry { Invoke-AzCore $true $false $args }
# ad / extension / Key Vault data-plane commands do not take --subscription.
function Invoke-AzGlobal { Invoke-AzCore $false $true $args }
function Invoke-AzGlobalTry { Invoke-AzCore $false $false $args }

function ConvertFrom-AzJson([string]$Text) {
    if (-not $Text -or $Text.Trim() -eq 'null') { return $null }
    return ($Text | ConvertFrom-Json)
}

# Long-running az commands (acr build, webapp deploy): stream the output to the console.
function Invoke-AzStream {
    $all = @($args) + $subArgs + @('--only-show-errors')
    $eap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try { & az @all 2>&1 | ForEach-Object { Write-Host "    $_" } } finally { $ErrorActionPreference = $eap }
    if ($LASTEXITCODE -ne 0) { throw "az $((@($args) | Select-Object -First 3) -join ' ') failed (exit $LASTEXITCODE). See the output above." }
}

function Get-MissingMessage([string]$What, [string]$Bicep, [string]$Wave) {
    return "$What not found in resource group '$ResourceGroup' (prefix '$NamePrefix'). Create it first:`n" +
    "  ./scripts/Deploy-WaveTargets.ps1 -Wave $Wave -ResourceGroup $ResourceGroup`n" +
    "  or deploy targets/$Bicep (parameters: targets/README.md)."
}

function Get-Me {
    if ($script:me) { return $script:me }
    $type = 'User'
    $id = Invoke-AzGlobalTry ad signed-in-user show --query id -o tsv
    if (-not $id) {
        $type = 'ServicePrincipal'
        $appId = Invoke-AzTry account show --query user.name -o tsv
        if ($appId) { $id = Invoke-AzGlobalTry ad sp show --id $appId --query id -o tsv }
    }
    $script:me = [pscustomobject]@{ Id = "$id".Trim(); Type = $type }
    return $script:me
}

# Returns $true when a new assignment was created (callers may need to wait for propagation).
function Grant-Role([string]$PrincipalId, [string]$PrincipalType, [string]$Role, [string]$Scope, [string]$Why) {
    if (-not $PrincipalId) { Write-Warning "Cannot check '$Role' ($Why): principal ID unknown."; return $false }
    $n = Invoke-AzTry role assignment list --scope $Scope --role $Role --include-inherited --fill-principal-name false --query "[?principalId=='$PrincipalId'] | length(@)" -o tsv
    if ($n -and [int]$n -gt 0) { Write-Note "$Role ($Why): already assigned"; return $false }
    Write-Note "Granting $Role ($Why)"
    $r = Invoke-AzTry role assignment create --assignee-object-id $PrincipalId --assignee-principal-type $PrincipalType --role $Role --scope $Scope -o none
    if ($null -eq $r) {
        Write-Warning ("Could not assign '$Role' ($Why). You need Owner or User Access Administrator on the scope. Ask an owner to run:`n" +
            "  az role assignment create --assignee-object-id $PrincipalId --assignee-principal-type $PrincipalType --role `"$Role`" --scope $Scope")
        return $false
    }
    return $true
}

function Get-Acr {
    $list = ConvertFrom-AzJson (Invoke-Az acr list -g $ResourceGroup --query '[].{name:name, loginServer:loginServer, id:id}' -o json)
    $acr = @($list) | Where-Object { $_ -and $_.name -like "acr$NamePrefix*" } | Select-Object -First 1
    if (-not $acr) { throw (Get-MissingMessage 'Container registry (acr<prefix>...)' 'acr.bicep' '1 (or 2)') }
    Write-Note "Container registry: $($acr.loginServer)"
    return $acr
}

# Builds an image in the cloud with ACR Tasks; falls back to a local Docker build + push if ACR Tasks are unavailable.
function Build-Image($Acr, [string]$Repository, [string]$Context, [string]$Dockerfile) {
    $image = "$($Acr.loginServer)/${Repository}:$ImageTag"
    Write-Note "Building $image with ACR Tasks (az acr build, 3-8 minutes)"
    $oldEnc = $env:PYTHONIOENCODING
    $env:PYTHONIOENCODING = 'utf-8'
    try {
        Invoke-AzStream acr build -r $Acr.name -t "${Repository}:$ImageTag" -t "${Repository}:latest" -f $Dockerfile $Context
        Write-Ok "Image pushed: $image"
        return $image
    }
    catch {
        $first = $_.Exception.Message
        $docker = Get-Command docker -ErrorAction SilentlyContinue
        if (-not $docker) { throw "$first`nIf ACR Tasks are not allowed in this subscription, install Docker and re-run (the script then builds locally)." }
        Write-Warning 'az acr build failed; trying a local Docker build and push instead.'
        $eap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
        try {
            & docker build -f (Join-Path $Context $Dockerfile) -t $image $Context 2>&1 | ForEach-Object { Write-Host "    $_" }
            if ($LASTEXITCODE -ne 0) { throw "docker build failed. First error: $first" }
            Invoke-Az acr login -n $Acr.name | Out-Null
            & docker push $image 2>&1 | ForEach-Object { Write-Host "    $_" }
            if ($LASTEXITCODE -ne 0) { throw 'docker push failed.' }
        }
        finally { $ErrorActionPreference = $eap }
        Write-Ok "Image pushed: $image"
        return $image
    }
    finally { $env:PYTHONIOENCODING = $oldEnc }
}

# Runs a command inside the cluster with `az aks command invoke` (no kubectl / network access needed locally).
function Invoke-Kubectl([string]$Command, [string[]]$Files = @(), [int]$Retries = 0) {
    $a = @('aks', 'command', 'invoke', '-g', $ResourceGroup, '-n', $aksName, '--command', $Command)
    foreach ($f in $Files) { $a += @('--file', $f) }
    $a += @('--query', '{exitCode:exitCode, logs:logs}', '-o', 'json')
    for ($i = 1; ; $i++) {
        $raw = Invoke-AzCore $true $false $a
        $r = $null; $logs = $script:lastAzError; $exit = 1
        if ($null -ne $raw) { $r = ConvertFrom-AzJson $raw; $logs = [string]$r.logs; $exit = [int]$r.exitCode }
        if ($exit -ne 0 -and $i -le $Retries -and $logs -match '(?i)forbidden|unauthorized|AuthorizationFailed|does not have authorization') {
            Write-Note "Cluster access not effective yet (role assignments take a few minutes); retrying in 30 s ($i/$Retries)"
            Start-Sleep -Seconds 30
            continue
        }
        if ($null -eq $raw) { throw "az aks command invoke failed:`n$logs" }
        return [pscustomobject]@{ ExitCode = $exit; Logs = "$logs".Trim() }
    }
}

function Get-ApiServiceIp {
    $cmd = 'for i in $(seq 1 36); do ip=$(kubectl get svc hotel-api -n hotel -o jsonpath=''{.status.loadBalancer.ingress[0].ip}''); if [ ${#ip} -gt 0 ]; then echo $ip; exit 0; fi; sleep 5; done; exit 1'
    $r = Invoke-Kubectl $cmd
    if ($r.ExitCode -eq 0 -and $r.Logs -match '(\d{1,3}\.){3}\d{1,3}') { return $Matches[0] }
    return $null
}

function Copy-Tree([string]$From, [string]$To, [string[]]$ExcludeDirs) {
    New-Item -ItemType Directory -Force -Path $To | Out-Null
    foreach ($item in Get-ChildItem -LiteralPath $From -Force) {
        if ($item.PSIsContainer) {
            if ($ExcludeDirs -notcontains $item.Name) { Copy-Tree $item.FullName (Join-Path $To $item.Name) $ExcludeDirs }
        }
        else { Copy-Item -LiteralPath $item.FullName -Destination $To }
    }
}

function Test-TcpPort([string]$HostName, [int]$Port, [int]$TimeoutMs = 3000) {
    $c = New-Object System.Net.Sockets.TcpClient
    try {
        $ar = $c.BeginConnect($HostName, $Port, $null, $null)
        if (-not $ar.AsyncWaitHandle.WaitOne($TimeoutMs)) { return $false }
        $c.EndConnect($ar)
        return $true
    }
    catch { return $false }
    finally { $c.Close() }
}

# Polls a URL until it returns HTTP 2xx. Returns the status code, or $null on timeout.
function Wait-Http([string]$Url, [int]$TimeoutSeconds = 180) {
    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    while ((Get-Date) -lt $deadline) {
        try {
            $r = Invoke-WebRequest -Uri $Url -UseBasicParsing -TimeoutSec 30
            if ([int]$r.StatusCode -ge 200 -and [int]$r.StatusCode -lt 300) { return [int]$r.StatusCode }
        }
        catch { Write-Verbose "  $Url : $($_.Exception.Message)" }
        Start-Sleep -Seconds 10
    }
    return $null
}

function Add-Result([string]$Name, [string]$Status, [string]$Url, [string]$Notes) {
    $results.Add([pscustomobject]@{ App = $Name; Status = $Status; Url = $Url; Notes = $Notes })
}

# ---------------------------------------------------------------------------------------------------------------
function Deploy-Api {
    Write-Step 'API: app/modern ModernHotel.API -> AKS (replaces the WCF hotel-svc), data in SQL Managed Instance'

    $acr = Get-Acr
    $aks = ConvertFrom-AzJson (Invoke-AzTry aks show -g $ResourceGroup -n $aksName --query '{id:id, location:location, power:powerState.code, principalId:identity.principalId, kubeletId:identityProfile.kubeletidentity.objectId, issuer:oidcIssuerProfile.issuerUrl, wi:securityProfile.workloadIdentity.enabled, subnet:agentPoolProfiles[0].vnetSubnetId}' -o json)
    if (-not $aks) { throw (Get-MissingMessage "AKS cluster $aksName" 'aks.bicep' '2') }
    if ($aks.power -ne 'Running') { throw "AKS cluster $aksName is $($aks.power). Start it: az aks start -g $ResourceGroup -n $aksName" }
    if (-not $aks.issuer -or -not $aks.wi) {
        throw "AKS cluster $aksName needs the OIDC issuer and workload identity (targets/aks.bicep enables both). Fix: az aks update -g $ResourceGroup -n $aksName --enable-oidc-issuer --enable-workload-identity"
    }
    Write-Note "AKS cluster: $aksName ($($aks.location))"

    $mis = ConvertFrom-AzJson (Invoke-Az sql mi list -g $ResourceGroup --query '[].{name:name, fqdn:fullyQualifiedDomainName, state:state}' -o json)
    $mi = @($mis) | Where-Object { $_ -and $_.name -like "sqlmi-$NamePrefix-*" } | Select-Object -First 1
    if (-not $mi) { throw (Get-MissingMessage 'SQL Managed Instance (sqlmi-<prefix>-...)' 'sqlmi.bicep' '2') }
    if ($mi.state -ne 'Ready') { Write-Warning "SQL MI $($mi.name) is '$($mi.state)', not Ready yet (first creation takes 1-6 hours). The API pods will keep restarting until it is Ready and the database user exists." }
    Write-Note "SQL Managed Instance: $($mi.fqdn) (database $SqlDatabaseName)"

    Write-Step 'API: permissions'
    $me = Get-Me
    [void](Grant-Role $aks.kubeletId 'ServicePrincipal' 'AcrPull' $acr.id 'AKS kubelet pulls images from the registry')
    if ($aks.subnet -and $aks.principalId) {
        # An internal load balancer in a bring-your-own subnet needs the cluster identity to join the subnet.
        [void](Grant-Role $aks.principalId 'ServicePrincipal' 'Network Contributor' $aks.subnet 'AKS creates the internal load balancer in snet-aks')
    }
    $newAdmin = Grant-Role $me.Id $me.Type 'Azure Kubernetes Service RBAC Cluster Admin' $aks.id 'you run kubectl through az aks command invoke'
    if ($newAdmin) { Write-Note 'New cluster role: the first kubectl call may retry for a few minutes while it propagates.' }

    Write-Step "API: workload identity $apiIdentityName (passwordless SQL access)"
    $q = '{id:id, clientId:clientId, principalId:principalId}'
    $ident = ConvertFrom-AzJson (Invoke-AzTry identity show -g $ResourceGroup -n $apiIdentityName --query $q -o json)
    if (-not $ident) {
        Write-Note "Creating user-assigned managed identity $apiIdentityName"
        $ident = ConvertFrom-AzJson (Invoke-Az identity create -g $ResourceGroup -n $apiIdentityName -l $aks.location --query $q -o json)
    }
    else { Write-Note "$apiIdentityName exists (client ID $($ident.clientId))" }
    $subject = "system:serviceaccount:${k8sNamespace}:$k8sServiceAccount"
    $fc = ConvertFrom-AzJson (Invoke-AzTry identity federated-credential show -g $ResourceGroup --identity-name $apiIdentityName -n hotel-api --query '{issuer:issuer, subject:subject}' -o json)
    if (-not $fc) {
        Write-Note "Federating it with Kubernetes service account $k8sNamespace/$k8sServiceAccount"
        Invoke-Az identity federated-credential create -g $ResourceGroup --identity-name $apiIdentityName -n hotel-api --issuer $aks.issuer --subject $subject --audiences api://AzureADTokenExchange -o none | Out-Null
    }
    elseif ($fc.issuer -ne $aks.issuer -or $fc.subject -ne $subject) {
        Write-Note 'Updating the federated credential (cluster issuer changed)'
        Invoke-Az identity federated-credential update -g $ResourceGroup --identity-name $apiIdentityName -n hotel-api --issuer $aks.issuer --subject $subject --audiences api://AzureADTokenExchange -o none | Out-Null
    }
    else { Write-Note 'Federated credential is up to date' }

    Write-Step "API: database $SqlDatabaseName and its Entra user on SQL MI"
    # A separate database on purpose: the EF Core model (Rooms.Type, datetime2, no RoomRates table, ...) does not match
    # the migrated legacy HotelDb, and MigrateOnStartup would try to create its tables there. The legacy hotel-web and
    # hotel-svc keep using HotelDb; the API creates and seeds ModernHotelDb on first start.
    $db = $SqlDatabaseName; $u = $apiIdentityName
    $createDb = "IF DB_ID(N'$db') IS NULL CREATE DATABASE [$db];"
    $createUser = "IF NOT EXISTS (SELECT 1 FROM sys.database_principals WHERE name = N'$u') CREATE USER [$u] FROM EXTERNAL PROVIDER; " +
    "ALTER ROLE db_datareader ADD MEMBER [$u]; ALTER ROLE db_datawriter ADD MEMBER [$u]; ALTER ROLE db_ddladmin ADD MEMBER [$u];"
    $sqlDone = $false
    $sqlcmd = Get-Command sqlcmd -ErrorAction SilentlyContinue
    $isGoSqlcmd = $false
    if ($sqlcmd) {
        $eap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
        try { $isGoSqlcmd = ((& sqlcmd --help 2>&1) -join ' ') -match 'authentication-method' } finally { $ErrorActionPreference = $eap }
    }
    if ($isGoSqlcmd -and $mi.state -eq 'Ready' -and (Test-TcpPort $mi.fqdn 1433)) {
        Write-Note 'go-sqlcmd found and SQL MI reachable: running the T-SQL as you (Entra admin)'
        $eap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
        try {
            $o1 = & sqlcmd -S $mi.fqdn -d master --authentication-method ActiveDirectoryDefault -b -Q $createDb 2>&1
            $ok1 = ($LASTEXITCODE -eq 0)
            $o2 = $null; $ok2 = $false
            if ($ok1) { $o2 = & sqlcmd -S $mi.fqdn -d $db --authentication-method ActiveDirectoryDefault -b -Q $createUser 2>&1; $ok2 = ($LASTEXITCODE -eq 0) }
        }
        finally { $ErrorActionPreference = $eap }
        if ($ok1 -and $ok2) { $sqlDone = $true; Write-Ok "Database $db and user [$u] ready" }
        else { Write-Warning "sqlcmd failed (are you the SQL MI Entra admin?):`n$((@($o1) + @($o2)) -join "`n")" }
    }
    if (-not $sqlDone) {
        $tsql = @"
-- Connect to $($mi.fqdn) as the SQL MI Entra admin (Microsoft Entra MFA), database master,
-- e.g. SSMS on the lab host (vm-$NamePrefix-hv), or: sqlcmd -S $($mi.fqdn) --authentication-method ActiveDirectoryDefault
$createDb
GO
USE [$db];
GO
IF NOT EXISTS (SELECT 1 FROM sys.database_principals WHERE name = N'$u')
    CREATE USER [$u] FROM EXTERNAL PROVIDER;
ALTER ROLE db_datareader ADD MEMBER [$u];
ALTER ROLE db_datawriter ADD MEMBER [$u];
ALTER ROLE db_ddladmin   ADD MEMBER [$u];
GO
"@
        Write-Host "`n    ACTION NEEDED - SQL MI is private, so run this T-SQL once (until then the API pods restart and" -ForegroundColor Yellow
        Write-Host "    recover on their own afterwards; no need to re-run this script):`n" -ForegroundColor Yellow
        $tsql -split "`n" | ForEach-Object { Write-Host "    $_" -ForegroundColor White }
        Write-Note "If CREATE USER says the principal cannot be found, give the SQL MI's identity the Directory Readers role (docs/07)."
    }

    Write-Step 'API: container image'
    $work = Join-Path $script:workDir 'api-src'
    Copy-Tree (Join-Path $repoRoot 'app\modern\src') (Join-Path $work 'src') @('bin', 'obj', '.vs')
    Copy-Item (Join-Path $repoRoot 'app\modern\Dockerfile.api') $work
    # app/modern/.dockerignore excludes Dockerfile*; the staged copy only ignores build output.
    [IO.File]::WriteAllText((Join-Path $work '.dockerignore'), "**/bin/`n**/obj/`n")
    $image = Build-Image $acr 'modern-hotel-api' $work 'Dockerfile.api'

    Write-Step "API: deploy to AKS (namespace $k8sNamespace)"
    $yaml = [IO.File]::ReadAllText((Join-Path $repoRoot 'app\modern\k8s\hotel-api.yaml'))
    $yaml = $yaml.Replace('${IMAGE}', $image).Replace('${WORKLOAD_CLIENT_ID}', $ident.clientId).Replace('${SQL_SERVER_FQDN}', $mi.fqdn).Replace('${SQL_DATABASE}', $db)
    $manifest = Join-Path $script:workDir 'hotel-api.yaml'
    [IO.File]::WriteAllText($manifest, $yaml, (New-Object System.Text.UTF8Encoding($false)))
    $r = Invoke-Kubectl 'kubectl apply -f hotel-api.yaml' @($manifest) 12
    $r.Logs -split "`n" | ForEach-Object { Write-Note $_ }
    if ($r.ExitCode -ne 0) { throw "kubectl apply failed (exit $($r.ExitCode))." }

    Write-Note 'Waiting for the rollout (up to 4 minutes)'
    $r = Invoke-Kubectl 'kubectl rollout status deployment/hotel-api -n hotel --timeout=240s'
    $rolledOut = ($r.ExitCode -eq 0)
    if ($rolledOut) { Write-Ok 'Pods are ready (database reachable, schema and seed data applied)' }
    else {
        Write-Warning 'The API pods are not ready yet. Usual cause: the SQL MI database user above does not exist yet, or SQL MI is not Ready.'
        $d = Invoke-Kubectl 'kubectl get pods -n hotel -o wide; kubectl logs deployment/hotel-api -n hotel --tail=25'
        $d.Logs -split "`n" | ForEach-Object { Write-Note $_ }
    }

    Write-Note 'Waiting for the internal load balancer IP'
    $ip = Get-ApiServiceIp
    if (-not $ip) {
        throw "The hotel-api service got no internal IP. Check: az aks command invoke -g $ResourceGroup -n $aksName --command `"kubectl describe svc hotel-api -n hotel`""
    }
    $script:apiUrl = "http://$ip/"
    Write-Ok "API internal URL: $($script:apiUrl)  (private: reachable from the landing-zone VNet, App Service VNet integration and the lab host)"
    $status = 'Deployed'; if (-not $rolledOut) { $status = 'Deployed, pods not ready' }
    Add-Result 'api' $status "$($script:apiUrl)api/rooms" "AKS $aksName, image $image, DB $db on $($mi.name). Health: $($script:apiUrl)health/ready (from the lab host)"
}

# ---------------------------------------------------------------------------------------------------------------
function Deploy-Web {
    Write-Step 'Web: app/modern ModernHotel.Web (.NET 10) -> App Service'

    $apps = ConvertFrom-AzJson (Invoke-Az webapp list -g $ResourceGroup --query '[].{name:name, host:defaultHostName, kind:kind}' -o json)
    $web = @($apps) | Where-Object { $_ -and $_.name -like "app-$NamePrefix-web-*" } | Select-Object -First 1
    if (-not $web) { throw (Get-MissingMessage 'Web app (app-<prefix>-web-...)' 'appservice.bicep' '2') }
    if ($web.kind -match 'linux') { throw "$($web.name) is a Linux web app; this script expects the Windows web app from targets/appservice.bicep." }
    Write-Note "Web app: $($web.name) (https://$($web.host))"

    $url = $ApiBaseUrl
    if (-not $url) { $url = $script:apiUrl }
    if (-not $url) {
        $aksExists = Invoke-AzTry aks show -g $ResourceGroup -n $aksName --query id -o tsv
        if ($aksExists) {
            Write-Note "Looking up the hotel-api internal IP on $aksName"
            $ip = Get-ApiServiceIp
            if ($ip) { $url = "http://$ip/" }
        }
    }
    if (-not $url) {
        throw "No API URL. Deploy the API first (-App api), or pass -ApiBaseUrl http://<api-address>/ ."
    }
    if (-not $url.EndsWith('/')) { $url += '/' }
    Write-Note "API base URL: $url"

    $vnet = Invoke-AzTry webapp vnet-integration list -g $ResourceGroup -n $web.name --query 'length(@)' -o tsv
    if ($url -match '^https?://10\.' -and $vnet -eq '0') {
        Write-Warning ("$($web.name) has no VNet integration (e.g. the Managed Instance plan), so it cannot reach the API's private IP. " +
            'Use the Standard plan of targets/appservice.bicep, or expose the API publicly and pass -ApiBaseUrl.')
    }

    Write-Step 'Web: runtime and settings'
    # targets/appservice.bicep defaults to .NET Framework 4.8 (v4.0) for the legacy app; the modern app needs .NET 10.
    Invoke-Az webapp config set -g $ResourceGroup -n $web.name --net-framework-version v10.0 --use-32bit-worker-process false -o none | Out-Null
    Invoke-Az webapp config appsettings set -g $ResourceGroup -n $web.name --settings "HotelApi__BaseUrl=$url" 'ASPNETCORE_ENVIRONMENT=Production' -o none | Out-Null
    Write-Ok '.NET 10 (64-bit), HotelApi__BaseUrl set'

    Write-Step 'Web: package'
    $zip = Join-Path $script:workDir 'modern-hotel-web.zip'
    $hasSdk10 = $false
    if (-not $UseRelease -and (Get-Command dotnet -ErrorAction SilentlyContinue)) {
        $hasSdk10 = [bool](@(& dotnet --list-sdks 2>$null) | Where-Object { $_ -match '^1\d\.' -and [int]($_ -split '\.')[0] -ge 10 })
    }
    if ($hasSdk10) {
        $pub = Join-Path $script:workDir 'web-publish'
        Write-Note 'dotnet publish app/modern/src/ModernHotel.Web (Release)'
        $eap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
        try { & dotnet publish (Join-Path $repoRoot 'app\modern\src\ModernHotel.Web\ModernHotel.Web.csproj') -c Release -o $pub --nologo -v q 2>&1 | ForEach-Object { Write-Note $_ } }
        finally { $ErrorActionPreference = $eap }
        if ($LASTEXITCODE -ne 0) { throw 'dotnet publish failed (see above). Re-run with -UseRelease to deploy the prebuilt release package.' }
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        [IO.Compression.ZipFile]::CreateFromDirectory($pub, $zip)
    }
    else {
        if ($ReleaseTag -eq 'latest') { $dl = "https://github.com/$ReleaseRepo/releases/latest/download/modern-hotel-web.zip" }
        else { $dl = "https://github.com/$ReleaseRepo/releases/download/$ReleaseTag/modern-hotel-web.zip" }
        Write-Note "Downloading $dl"
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        Invoke-WebRequest -Uri $dl -OutFile $zip -UseBasicParsing
    }
    Write-Ok ("Package ready ({0:N1} MB)" -f ((Get-Item $zip).Length / 1MB))

    Write-Step 'Web: zip deploy (Entra sign-in; basic auth stays disabled)'
    Invoke-AzStream webapp deploy -g $ResourceGroup -n $web.name --src-path $zip --type zip --restart true
    $site = "https://$($web.host)/"
    Write-Note "Waiting for $($site)health"
    $h = Wait-Http "$($site)health" 240
    $status = 'Deployed'; $notes = "API $url"
    if ($h) {
        Write-Ok "Health check OK ($($site)health)"
        $home_ = Wait-Http $site 60
        if (-not $home_) { $status = 'Deployed, home page error'; $notes += ' - home page failed: check the API (pods ready? VNet integration?)' }
    }
    else { $status = 'Deployed, not healthy yet'; $notes += ' - /health did not answer yet; check Log stream in the portal' }
    Add-Result 'web' $status $site $notes
}

# ---------------------------------------------------------------------------------------------------------------
function Deploy-Loyalty {
    Write-Step 'Loyalty: legacy loyalty.war (Java 8 / Tomcat 9, unchanged) -> Container Apps  [lift-and-containerize]'

    Write-Note 'Making sure the Azure CLI containerapp extension is installed'
    Invoke-AzGlobal extension add --name containerapp --upgrade -o none | Out-Null

    $acr = Get-Acr
    $envName = "cae-$NamePrefix"
    $caEnv = ConvertFrom-AzJson (Invoke-AzTry containerapp env show -g $ResourceGroup -n $envName --query '{id:id, internal:properties.vnetConfiguration.internal}' -o json)
    if (-not $caEnv) { throw (Get-MissingMessage "Container Apps environment $envName" 'aca.bicep' '1') }
    $idName = "id-$NamePrefix-loyalty"
    $uami = ConvertFrom-AzJson (Invoke-AzTry identity show -g $ResourceGroup -n $idName --query '{id:id, principalId:principalId}' -o json)
    if (-not $uami) { throw (Get-MissingMessage "Managed identity $idName" 'aca.bicep' '1') }
    Write-Note "Container Apps environment: $envName, identity $idName"

    $servers = ConvertFrom-AzJson (Invoke-Az postgres flexible-server list -g $ResourceGroup --query '[].{name:name, fqdn:fullyQualifiedDomainName, login:administratorLogin, pwd:authConfig.passwordAuth, state:state}' -o json)
    $pg = @($servers) | Where-Object { $_ -and $_.name -like "psql-$NamePrefix-*" } | Select-Object -First 1
    if (-not $pg) { throw (Get-MissingMessage 'PostgreSQL flexible server (psql-<prefix>-...)' 'postgres-flex.bicep' '1') }
    if ($pg.pwd -ne 'Enabled' -or -not $pg.login) {
        throw ("PostgreSQL server $($pg.name) is Entra-only. The unchanged Java 8 app signs in with a password, so turn on password auth:`n" +
            "  ./scripts/Deploy-WaveTargets.ps1 -Wave 1 -ResourceGroup $ResourceGroup   (password auth is its default; it saves the admin password as '$PostgresPasswordSecretName' in the migration vault)`n" +
            "Passwordless is the Copilot path in docs/10 (Java 21 / Spring Boot 3).")
    }
    if ($pg.state -ne 'Ready') { Write-Warning "PostgreSQL server $($pg.name) is '$($pg.state)'. Start it: az postgres flexible-server start -g $ResourceGroup -n $($pg.name)" }
    Write-Note "PostgreSQL: $($pg.fqdn) (login $($pg.login), database loyalty)"

    $kvName = $KeyVaultName
    if (-not $kvName) {
        $vaults = ConvertFrom-AzJson (Invoke-Az keyvault list -g $ResourceGroup --query '[].name' -o json)
        $kvName = @($vaults) | Where-Object { $_ -like "kv$($NamePrefix.ToLowerInvariant())mig*" } | Select-Object -First 1
    }
    if (-not $kvName) { throw (Get-MissingMessage 'Migration Key Vault (kv<prefix>mig...)' 'migration-vault.bicep' '1') }
    $kv = ConvertFrom-AzJson (Invoke-Az keyvault show -g $ResourceGroup -n $kvName --query '{id:id, uri:properties.vaultUri}' -o json)
    $has = Invoke-AzGlobalTry keyvault secret list --vault-name $kvName --query "[?name=='$PostgresPasswordSecretName'] | length(@)" -o tsv
    if ($has -eq '0') {
        throw ("Secret '$PostgresPasswordSecretName' not found in Key Vault $kvName. Run ./scripts/Deploy-WaveTargets.ps1 -Wave 1 -ResourceGroup $ResourceGroup, " +
            "or store the PostgreSQL admin password yourself: az keyvault secret set --vault-name $kvName -n $PostgresPasswordSecretName --value <password>")
    }
    if ($null -eq $has) { Write-Warning "Could not list secrets in $kvName (no data-plane access?). Continuing; Container Apps reads it with its own identity." }
    $secretUri = "$($kv.uri.TrimEnd('/'))/secrets/$PostgresPasswordSecretName"
    Write-Note "Password: Key Vault reference $secretUri (resolved by Container Apps; not read by this script)"

    Write-Step 'Loyalty: permissions for the app identity'
    $n1 = Grant-Role $uami.principalId 'ServicePrincipal' 'AcrPull' $acr.id 'Container Apps pulls the image'
    $n2 = Grant-Role $uami.principalId 'ServicePrincipal' 'Key Vault Secrets User' $kv.id 'Container Apps reads the PostgreSQL password'
    if ($n1 -or $n2) { Write-Note 'New role assignments: waiting 45 s for them to propagate'; Start-Sleep -Seconds 45 }

    Write-Step 'Loyalty: container image (Maven build of the unchanged source, then Tomcat 9 + JDK 8)'
    $image = Build-Image $acr 'loyalty-legacy' (Join-Path $repoRoot 'app\legacy-java') 'Dockerfile.aca'

    Write-Step "Loyalty: Container App $LoyaltyAppName"
    $secretArg = "db-password=keyvaultref:$secretUri,identityref:$($uami.id)"
    # Same settings hotel-java reads from /etc/loyalty/application.properties, as Spring Boot environment variables.
    # The init script is idempotent: it creates and seeds the tables only if the loyalty DB is still empty (doc 11 skipped).
    $envVars = @(
        "SPRING_DATASOURCE_URL=jdbc:postgresql://$($pg.fqdn):5432/loyalty?sslmode=require",
        "SPRING_DATASOURCE_USERNAME=$($pg.login)",
        'SPRING_DATASOURCE_PASSWORD=secretref:db-password',
        'SPRING_SQL_INIT_MODE=always',
        'SPRING_SQL_INIT_PLATFORM=postgresql',
        'SPRING_SQL_INIT_SCHEMA_LOCATIONS=file:/opt/loyalty/loyalty-db-postgres.sql',
        'SPRING_SQL_INIT_CONTINUE_ON_ERROR=true'
    )
    $exists = Invoke-AzTry containerapp show -g $ResourceGroup -n $LoyaltyAppName --query id -o tsv
    for ($attempt = 1; ; $attempt++) {
        try {
            if ($exists) {
                Write-Note 'Updating the existing app (identity, registry, secret, image, settings)'
                Invoke-Az containerapp identity assign -g $ResourceGroup -n $LoyaltyAppName --user-assigned $uami.id -o none | Out-Null
                Invoke-Az containerapp registry set -g $ResourceGroup -n $LoyaltyAppName --server $acr.loginServer --identity $uami.id -o none | Out-Null
                Invoke-Az containerapp secret set -g $ResourceGroup -n $LoyaltyAppName --secrets $secretArg -o none | Out-Null
                $a = @('containerapp', 'update', '-g', $ResourceGroup, '-n', $LoyaltyAppName, '--image', $image, '--set-env-vars') + $envVars + @('-o', 'none')
                Invoke-AzCore $true $true $a | Out-Null
            }
            else {
                Write-Note 'Creating the app (external HTTPS ingress, 1 replica, 0.5 vCPU / 1 GiB)'
                $a = @('containerapp', 'create', '-g', $ResourceGroup, '-n', $LoyaltyAppName, '--environment', $envName, '--image', $image,
                    '--user-assigned', $uami.id, '--registry-server', $acr.loginServer, '--registry-identity', $uami.id,
                    '--secrets', $secretArg, '--ingress', 'external', '--target-port', '8080',
                    '--cpu', '0.5', '--memory', '1.0Gi', '--min-replicas', '1', '--max-replicas', '1', '--env-vars') + $envVars + @('-o', 'none')
                Invoke-AzCore $true $true $a | Out-Null
            }
            break
        }
        catch {
            if ($attempt -ge 4) { throw }
            Write-Warning "Attempt $attempt failed (often role assignments still propagating); retrying in 30 s.`n$($_.Exception.Message)"
            Start-Sleep -Seconds 30
            $exists = Invoke-AzTry containerapp show -g $ResourceGroup -n $LoyaltyAppName --query id -o tsv
        }
    }
    $fqdn = Invoke-Az containerapp show -g $ResourceGroup -n $LoyaltyAppName --query properties.configuration.ingress.fqdn -o tsv
    $base = "https://$fqdn/loyalty/"
    Write-Ok "Container App ready: $base"

    $status = 'Deployed'; $notes = "image $image; PostgreSQL $($pg.name) as $($pg.login)"
    if ($caEnv.internal) {
        $notes += '; environment is internal-only: test from the VNet'
    }
    else {
        Write-Note 'Waiting for Tomcat and Spring Boot to start (1-3 minutes)'
        if (Wait-Http "$($base)actuator/health" 300) {
            Write-Ok 'actuator/health is UP'
            try {
                $members = Invoke-RestMethod -Uri "$($base)api/members" -TimeoutSec 30
                Write-Ok "$(@($members).Count) loyalty members returned by $($base)api/members"
                $notes += "; $(@($members).Count) members"
            }
            catch { $status = 'Deployed, API error'; $notes += '; /api/members failed: see Log stream / database grants (docs/10)' }
        }
        else { $status = 'Deployed, not healthy yet'; $notes += '; not healthy yet: az containerapp logs show -n ' + $LoyaltyAppName + ' -g ' + $ResourceGroup + ' --follow' }
    }
    Add-Result 'loyalty' $status $base $notes
}

# ---------------------------------------------------------------------------------------------------------------
Write-Step 'Checking prerequisites'
if (-not (Get-Command az -ErrorAction SilentlyContinue)) { throw 'Azure CLI (az) not found. Install it: https://aka.ms/installazurecli' }
$acct = ConvertFrom-AzJson (Invoke-AzTry account show --query '{name:name, id:id, user:user.name}' -o json)
if (-not $acct) { throw 'Not signed in to Azure (or -Subscription is wrong). Run `az login` first.' }
if (-not (Invoke-AzTry group show -n $ResourceGroup --query id -o tsv)) { throw "Resource group '$ResourceGroup' not found in subscription '$($acct.name)'." }
Write-Note "Subscription $($acct.name) ($($acct.id)) | Resource group $ResourceGroup | Prefix $NamePrefix | Signed in as $($acct.user)"

$script:workDir = Join-Path ([IO.Path]::GetTempPath()) ("mhcat-shortcut-{0}" -f [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $script:workDir -Force | Out-Null

$apps = @($App); if ($App -eq 'all') { $apps = @('api', 'web', 'loyalty') }
$failed = 0
try {
    foreach ($a in $apps) {
        try {
            switch ($a) {
                'api' { Deploy-Api }
                'web' { Deploy-Web }
                'loyalty' { Deploy-Loyalty }
            }
        }
        catch {
            $failed++
            if ($App -ne 'all') { throw }
            Write-Host "`n    $a FAILED: $($_.Exception.Message)" -ForegroundColor Red
            Add-Result $a 'FAILED' '-' "see the error above; fix it and re-run with -App $a"
        }
    }
}
finally {
    Remove-Item -LiteralPath $script:workDir -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host "`n---- Shortcut deployment summary ----" -ForegroundColor Green
$results | Format-Table -AutoSize -Wrap App, Status, Url | Out-String -Width 200 | Write-Host
foreach ($r in $results) { Write-Host ("  {0,-8} {1}" -f $r.App, $r.Notes) }
Write-Host @"

Notes:
  - api: private (internal load balancer). Test it from the lab host: Invoke-RestMethod http://<ip>/api/rooms
  - web: runs .NET 10 on App Service and calls the API through VNet integration.
  - loyalty: the UNCHANGED Java 8 app in a container (lift-and-containerize). The real modernization
    (Java 21, Spring Boot 3, passwordless PostgreSQL) is the Copilot path in docs/10-java-to-aca.md.
"@
if ($failed -gt 0) { exit 1 }
