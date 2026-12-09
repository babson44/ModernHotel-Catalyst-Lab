#Requires -Version 5.1
#Requires -RunAsAdministrator
<#
.SYNOPSIS
  Silently installs the Hyper-V replication provider (Azure Site Recovery provider + Recovery Services agent) on the
  lab host and registers it with your Azure Catalyst project, using the key file downloaded from the portal.
.DESCRIPTION
  Follows "Install and register the provider > Use commands" in
  https://learn.microsoft.com/azure/migrate/tutorial-migrate-hyper-v?view=migrate#install-and-register-the-provider
    AzureSiteRecoveryProvider.exe /q /x:<folder>
    setupdr.exe /i
    DRConfigurator.exe /r /Credentials <key file>
  The key file is valid for 5 days after it is generated. Copy it to C:\Lab\keys (for example through the Bastion
  session's clipboard/file transfer) before running this script.
.EXAMPLE
  C:\Lab\scripts\Register-ReplicationProvider.ps1 -KeyFilePath C:\Lab\keys\hotel-catalyst.VaultCredentials
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateScript({ Test-Path $_ -PathType Leaf })][string]$KeyFilePath,
    [string]$InstallerPath = 'C:\Lab\tools\AzureSiteRecoveryProvider.exe',
    [string]$FriendlyName = $env:COMPUTERNAME
)
$ErrorActionPreference = 'Stop'
$log = 'C:\Lab\logs\replication-provider.log'
New-Item -ItemType Directory -Path (Split-Path $log) -Force | Out-Null
function Log([string]$m) { $line = "{0:u} {1}" -f (Get-Date), $m; Write-Host $line; Add-Content -Path $log -Value $line }

if (-not (Test-Path $InstallerPath)) {
    Log "Provider installer not found at $InstallerPath - downloading from https://aka.ms/downloaddra"
    New-Item -ItemType Directory -Path (Split-Path $InstallerPath) -Force | Out-Null
    Invoke-WebRequest -Uri 'https://aka.ms/downloaddra' -OutFile $InstallerPath -UseBasicParsing
}

$installDir = Join-Path $env:ProgramFiles 'Microsoft Azure Site Recovery Provider'
$configurator = Join-Path $installDir 'DRConfigurator.exe'

if (-not (Test-Path $configurator)) {
    $extract = Join-Path $env:TEMP 'ASRProvider'
    if (Test-Path $extract) { Remove-Item $extract -Recurse -Force }
    Log "Extracting $InstallerPath"
    $p = Start-Process -FilePath $InstallerPath -ArgumentList "/q /x:`"$extract`"" -Wait -PassThru
    if (-not (Test-Path (Join-Path $extract 'setupdr.exe'))) { throw "Extraction failed (exit $($p.ExitCode))." }
    Log 'Installing provider (setupdr.exe /i); log: %ProgramData%\ASRLogs\DRASetupWizard.log'
    $p = Start-Process -FilePath (Join-Path $extract 'setupdr.exe') -ArgumentList '/i' -WorkingDirectory $extract -Wait -PassThru
    if ($p.ExitCode -ne 0) { throw "setupdr.exe /i failed with exit code $($p.ExitCode). See $env:ProgramData\ASRLogs\DRASetupWizard.log" }
    Remove-Item $extract -Recurse -Force -ErrorAction SilentlyContinue
}
else { Log 'Provider already installed; skipping install.' }

Log "Registering $FriendlyName with the key file $KeyFilePath"
$p = Start-Process -FilePath $configurator -ArgumentList "/r /Friendlyname `"$FriendlyName`" /Credentials `"$KeyFilePath`"" -WorkingDirectory $installDir -Wait -PassThru
if ($p.ExitCode -ne 0) {
    throw "DRConfigurator.exe /r failed with exit code $($p.ExitCode). Common causes: key file older than 5 days, host already registered to another project (deregister first), no outbound access to *.hypervrecoverymanager.windowsazure.com. Logs: $env:ProgramData\ASRLogs"
}
Log 'Registration succeeded. In the portal, finalize registration (it can take up to 15-30 minutes for the host to appear), then continue with docs/06-lift-and-shift.md.'
Log 'Tip: delete the key file once registration is finalized: Remove-Item ' + $KeyFilePath
