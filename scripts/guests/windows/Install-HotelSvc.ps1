#Requires -Version 5.1
<#
.SYNOPSIS
  Installs the legacy WCF reservation/rates service (.NET Framework 4.8) on IIS in hotel-svc.
.DESCRIPTION
  SOAP:  http://hotel-svc.modernhotel.lab/ReservationService.svc
  REST:  http://hotel-svc.modernhotel.lab/ReservationService.svc/rest/health
  Returns 'REBOOT_REQUIRED' when .NET Framework 4.8 needs a restart.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$PackagePath,
    [string]$DotNetInstallerPath,
    [Parameter(Mandatory)][string]$SqlAppPassword,
    [string]$SitePath = 'C:\inetpub\hotelsvc'
)
$ErrorActionPreference = 'Stop'

$release = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\NET Framework Setup\NDP\v4\Full' -ErrorAction SilentlyContinue).Release
if (-not $release -or $release -lt 528040) {
    if (-not $DotNetInstallerPath -or -not (Test-Path $DotNetInstallerPath)) { throw ".NET Framework 4.8 is required (Release=$release) but no installer was provided." }
    "Installing .NET Framework 4.8 (current Release=$release)"
    $p = Start-Process -FilePath $DotNetInstallerPath -ArgumentList '/q /norestart' -Wait -PassThru
    if ($p.ExitCode -in 1641, 3010) { 'REBOOT_REQUIRED'; return }
    if ($p.ExitCode -ne 0) { throw ".NET Framework 4.8 installer failed with exit code $($p.ExitCode)." }
}

# IIS + ASP.NET 4.x + WCF HTTP activation (needed for .svc handler mapping)
$features = 'Web-Server', 'Web-Asp-Net45', 'Web-Net-Ext45', 'Web-ISAPI-Ext', 'Web-ISAPI-Filter', 'Web-Default-Doc',
    'Web-Http-Errors', 'Web-Static-Content', 'Web-Http-Logging', 'Web-Mgmt-Console', 'NET-WCF-HTTP-Activation45'
$r = Install-WindowsFeature -Name $features
if ($r.RestartNeeded -eq 'Yes') { 'REBOOT_REQUIRED'; return }
Import-Module WebAdministration

if (Test-Path $SitePath) { Remove-Item $SitePath -Recurse -Force }
New-Item -ItemType Directory -Path $SitePath -Force | Out-Null
Expand-Archive -Path $PackagePath -DestinationPath $SitePath -Force
$webConfig = Join-Path $SitePath 'Web.config'
if (-not (Test-Path (Join-Path $SitePath 'ReservationService.svc'))) { throw "ReservationService.svc not found in $PackagePath." }

[xml]$cfg = Get-Content -Path $webConfig -Raw
$cs = $cfg.configuration.connectionStrings.add | Where-Object name -eq 'HotelDb'
if ($cs) { $cs.connectionString = $cs.connectionString.Replace('__HOTEL_SQL_APP_PASSWORD__', $SqlAppPassword) }
$cfg.Save($webConfig)
$SqlAppPassword = $null

if (-not (Test-Path 'IIS:\AppPools\HotelSvc')) { New-WebAppPool -Name 'HotelSvc' | Out-Null }
Set-ItemProperty 'IIS:\AppPools\HotelSvc' -Name managedRuntimeVersion -Value 'v4.0'
Set-ItemProperty 'IIS:\AppPools\HotelSvc' -Name managedPipelineMode -Value 0
Set-ItemProperty 'IIS:\AppPools\HotelSvc' -Name processModel.identityType -Value 4

$acl = Get-Acl $webConfig
$acl.SetAccessRuleProtection($true, $false)
foreach ($id in 'NT AUTHORITY\SYSTEM', 'IIS APPPOOL\HotelSvc') {
    $acl.AddAccessRule((New-Object System.Security.AccessControl.FileSystemAccessRule($id, 'Read', 'Allow')))
}
$acl.AddAccessRule((New-Object System.Security.AccessControl.FileSystemAccessRule('BUILTIN\Administrators', 'FullControl', 'Allow')))
Set-Acl -Path $webConfig -AclObject $acl
icacls.exe $SitePath /grant 'IIS APPPOOL\HotelSvc:(OI)(CI)RX' /T /Q | Out-Null

# Encrypt <connectionStrings> (RSA machine key) so the SQL password is not stored in clear text; transparent to WCF.
$regiis = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\aspnet_regiis.exe'
& $regiis -pef 'connectionStrings' $SitePath -prov 'RsaProtectedConfigurationProvider' | Out-Null
if ($LASTEXITCODE -ne 0) { throw "aspnet_regiis -pef failed with exit code $LASTEXITCODE." }
& $regiis -pa 'NetFrameworkConfigurationKey' 'IIS APPPOOL\HotelSvc' | Out-Null

Set-ItemProperty 'IIS:\Sites\Default Web Site' -Name physicalPath -Value $SitePath
Set-ItemProperty 'IIS:\Sites\Default Web Site' -Name applicationPool -Value 'HotelSvc'
Restart-WebAppPool -Name 'HotelSvc' -ErrorAction SilentlyContinue
Start-Website -Name 'Default Web Site' -ErrorAction SilentlyContinue

if (-not (Get-NetFirewallRule -Name 'Lab-HTTP-80' -ErrorAction SilentlyContinue)) {
    New-NetFirewallRule -Name 'Lab-HTTP-80' -DisplayName 'Hotel service (TCP 80)' -Protocol TCP -LocalPort 80 -Direction Inbound -Action Allow -Profile Any | Out-Null
}

$ok = $false
for ($i = 0; $i -lt 12 -and -not $ok; $i++) {
    try {
        $resp = Invoke-WebRequest -Uri 'http://localhost/ReservationService.svc/rest/health' -UseBasicParsing -TimeoutSec 60
        "GET /ReservationService.svc/rest/health -> $($resp.StatusCode): $($resp.Content)"
        $ok = $resp.Content -match '"status"\s*:\s*"OK"'
    }
    catch { Start-Sleep -Seconds 10 }
}
if (-not $ok) { 'WARNING: WCF health did not return OK yet; the host smoke test will re-check.' }
Remove-Item $PackagePath -Force -ErrorAction SilentlyContinue
"hotel-svc installed at $SitePath"
