#Requires -Version 5.1
<#
.SYNOPSIS
  Installs the legacy Grand Azure Hotel front-end (ASP.NET MVC 5 / .NET Framework 4.8) on IIS in hotel-web.
.DESCRIPTION
  Idempotent; returns 'REBOOT_REQUIRED' when the .NET Framework 4.8 installer needs a restart (the host restarts the
  guest and runs this script again). The SQL app password is injected into Web.config at install time only.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$PackagePath,
    [string]$DotNetInstallerPath,
    [Parameter(Mandatory)][string]$SqlAppPassword,
    [ValidateSet('Sql', 'Xml')][string]$DataMode = 'Sql',
    [string]$SitePath = 'C:\inetpub\hotelweb'
)
$ErrorActionPreference = 'Stop'

# --- .NET Framework 4.8 (WS2016 ships 4.6.2) --------------------------------------------------------------------
$release = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\NET Framework Setup\NDP\v4\Full' -ErrorAction SilentlyContinue).Release
if (-not $release -or $release -lt 528040) {
    if (-not $DotNetInstallerPath -or -not (Test-Path $DotNetInstallerPath)) { throw ".NET Framework 4.8 is required (Release=$release) but no installer was provided." }
    "Installing .NET Framework 4.8 (current Release=$release)"
    $p = Start-Process -FilePath $DotNetInstallerPath -ArgumentList '/q /norestart' -Wait -PassThru
    if ($p.ExitCode -in 1641, 3010) { 'REBOOT_REQUIRED'; return }
    if ($p.ExitCode -ne 0) { throw ".NET Framework 4.8 installer failed with exit code $($p.ExitCode)." }
}

# --- IIS + ASP.NET 4.x ----------------------------------------------------------------------------------------------
$features = 'Web-Server', 'Web-Asp-Net45', 'Web-Net-Ext45', 'Web-ISAPI-Ext', 'Web-ISAPI-Filter', 'Web-Default-Doc',
    'Web-Http-Errors', 'Web-Static-Content', 'Web-Http-Logging', 'Web-Request-Monitor', 'Web-Filtering', 'Web-Mgmt-Console'
$r = Install-WindowsFeature -Name $features
if ($r.RestartNeeded -eq 'Yes') { 'REBOOT_REQUIRED'; return }
Import-Module WebAdministration

# --- Deploy package -------------------------------------------------------------------------------------------------
if (Test-Path $SitePath) { Remove-Item $SitePath -Recurse -Force }
New-Item -ItemType Directory -Path $SitePath -Force | Out-Null
Expand-Archive -Path $PackagePath -DestinationPath $SitePath -Force
$webConfig = Join-Path $SitePath 'Web.config'
if (-not (Test-Path $webConfig)) { throw "Web.config not found in $PackagePath (package layout must have the site at the zip root)." }

[xml]$cfg = Get-Content -Path $webConfig -Raw
$cs = $cfg.configuration.connectionStrings.add | Where-Object name -eq 'HotelDb'
if ($cs) { $cs.connectionString = $cs.connectionString.Replace('__HOTEL_SQL_APP_PASSWORD__', $SqlAppPassword) }
$mode = $cfg.configuration.appSettings.add | Where-Object key -eq 'HotelDataMode'
if ($mode) { $mode.value = $DataMode }
$cfg.Save($webConfig)
$SqlAppPassword = $null

# --- App pool + site ------------------------------------------------------------------------------------------------
if (-not (Test-Path 'IIS:\AppPools\HotelWeb')) { New-WebAppPool -Name 'HotelWeb' | Out-Null }
Set-ItemProperty 'IIS:\AppPools\HotelWeb' -Name managedRuntimeVersion -Value 'v4.0'
Set-ItemProperty 'IIS:\AppPools\HotelWeb' -Name managedPipelineMode -Value 0   # Integrated
Set-ItemProperty 'IIS:\AppPools\HotelWeb' -Name processModel.identityType -Value 4   # ApplicationPoolIdentity

# Web.config holds a credential: only SYSTEM, Administrators and the app pool identity may read it.
$acl = Get-Acl $webConfig
$acl.SetAccessRuleProtection($true, $false)
foreach ($id in 'NT AUTHORITY\SYSTEM', 'IIS APPPOOL\HotelWeb') {
    $acl.AddAccessRule((New-Object System.Security.AccessControl.FileSystemAccessRule($id, 'Read', 'Allow')))
}
$acl.AddAccessRule((New-Object System.Security.AccessControl.FileSystemAccessRule('BUILTIN\Administrators', 'FullControl', 'Allow')))
Set-Acl -Path $webConfig -AclObject $acl
icacls.exe $SitePath /grant 'IIS APPPOOL\HotelWeb:(OI)(CI)RX' /T /Q | Out-Null
if ($DataMode -eq 'Xml') { icacls.exe (Join-Path $SitePath 'App_Data') /grant 'IIS APPPOOL\HotelWeb:(OI)(CI)M' /T /Q | Out-Null }

# Encrypt <connectionStrings> (RSA machine key) so the SQL password is not stored in clear text; transparent to ASP.NET.
$regiis = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\aspnet_regiis.exe'
& $regiis -pef 'connectionStrings' $SitePath -prov 'RsaProtectedConfigurationProvider' | Out-Null
if ($LASTEXITCODE -ne 0) { throw "aspnet_regiis -pef failed with exit code $LASTEXITCODE." }
& $regiis -pa 'NetFrameworkConfigurationKey' 'IIS APPPOOL\HotelWeb' | Out-Null

Set-ItemProperty 'IIS:\Sites\Default Web Site' -Name physicalPath -Value $SitePath
Set-ItemProperty 'IIS:\Sites\Default Web Site' -Name applicationPool -Value 'HotelWeb'
Start-WebAppPool -Name 'HotelWeb' -ErrorAction SilentlyContinue
Restart-WebAppPool -Name 'HotelWeb' -ErrorAction SilentlyContinue
Start-Website -Name 'Default Web Site' -ErrorAction SilentlyContinue

Enable-NetFirewallRule -DisplayGroup 'World Wide Web Services (HTTP)' -ErrorAction SilentlyContinue
if (-not (Get-NetFirewallRule -Name 'Lab-HTTP-80' -ErrorAction SilentlyContinue)) {
    New-NetFirewallRule -Name 'Lab-HTTP-80' -DisplayName 'Hotel web (TCP 80)' -Protocol TCP -LocalPort 80 -Direction Inbound -Action Allow -Profile Any | Out-Null
}

# --- Local warm-up / check ------------------------------------------------------------------------------------------
$ok = $false
for ($i = 0; $i -lt 12 -and -not $ok; $i++) {
    try {
        $resp = Invoke-WebRequest -Uri 'http://localhost/health' -UseBasicParsing -TimeoutSec 60
        "GET /health -> $($resp.StatusCode): $($resp.Content)"
        $ok = $resp.Content -like 'OK*'
    }
    catch { Start-Sleep -Seconds 10 }
}
if (-not $ok) { 'WARNING: /health did not return OK yet (SQL may still be starting); the host smoke test will re-check.' }
Remove-Item $PackagePath -Force -ErrorAction SilentlyContinue
"hotel-web installed at $SitePath (DataMode=$DataMode)"
