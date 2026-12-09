#Requires -Version 5.1
#Requires -RunAsAdministrator
<#
.SYNOPSIS
  Extracts the Azure Catalyst Collector package (pre-downloaded to C:\Lab\tools by the bootstrap) and starts its
  installer, so you can run the offline, hypervisor-agnostic discovery path described in docs/03-discover-collector.md.
.DESCRIPTION
  The Collector treats every guest as a physical server: you give it the guest IPs and credentials, it collects
  inventory/performance offline and you export a ZIP that you import into a (new) Azure Catalyst project.
  The package layout and installer switches can change between Collector releases, so this script only extracts the
  package and launches whatever installer it contains (interactive). Check the Collector page on Microsoft Learn for
  the current download and requirements.
.EXAMPLE
  C:\Lab\scripts\Install-Collector.ps1
  C:\Lab\scripts\Install-Collector.ps1 -ExportTargets C:\Lab\collector-targets.csv
#>
[CmdletBinding()]
param(
    [string]$PackagePath = 'C:\Lab\tools\AzureMigrateCollector.zip',
    [string]$DownloadUrl = 'https://aka.ms/Migrate/DownloadCollector',
    [string]$Destination = 'C:\Lab\collector',
    [string]$ExportTargets
)
$ErrorActionPreference = 'Stop'

if ($ExportTargets) {
    # Helper: a CSV of the lab guests to paste into the Collector's "add servers" step.
    $manifestPath = @((Join-Path $PSScriptRoot 'LabManifest.psd1'), (Join-Path $PSScriptRoot 'host\LabManifest.psd1'), 'C:\Lab\scripts\LabManifest.psd1') |
        Where-Object { Test-Path $_ } | Select-Object -First 1
    $m = Import-PowerShellDataFile $manifestPath
    $m.Guests | ForEach-Object {
        [pscustomobject]@{ Name = $_.Name; FQDN = "$($_.Name).$($m.DomainSuffix)"; IPAddress = $_.IP; OSType = $_.Os; Role = $_.Role }
    } | Export-Csv -Path $ExportTargets -NoTypeInformation -Encoding UTF8
    Write-Host "Wrote $ExportTargets (credentials: labadmin / Key Vault secret lab-admin-password)"
    return
}

if (-not (Test-Path $PackagePath) -or (Get-Item $PackagePath).Length -lt 100KB) {
    Write-Host "Downloading the Collector from $DownloadUrl"
    New-Item -ItemType Directory -Path (Split-Path $PackagePath) -Force | Out-Null
    Invoke-WebRequest -Uri $DownloadUrl -OutFile $PackagePath -UseBasicParsing
}

$bytes = [System.IO.File]::ReadAllBytes($PackagePath)[0..1]
$isZip = ($bytes[0] -eq 0x50 -and $bytes[1] -eq 0x4B)
if ($isZip) {
    if (Test-Path $Destination) { Remove-Item $Destination -Recurse -Force }
    Expand-Archive -Path $PackagePath -DestinationPath $Destination -Force
    Write-Host "Extracted to $Destination"
    $installer = Get-ChildItem $Destination -Recurse -Include '*.msi', 'setup*.exe', '*Installer*.exe', '*Collector*.exe', '*Install*.ps1' -File |
        Sort-Object { $_.FullName.Length } | Select-Object -First 1
}
else {
    # The download link may serve an installer directly instead of a ZIP.
    $installer = Get-Item $PackagePath
    if ($installer.Extension -notin '.exe', '.msi') {
        $renamed = [IO.Path]::ChangeExtension($PackagePath, '.exe')
        Copy-Item $PackagePath $renamed -Force
        $installer = Get-Item $renamed
    }
}

if (-not $installer) {
    Write-Warning "No installer found in $Destination. Open the folder and follow the README in the package / docs/03-discover-collector.md."
    Start-Process explorer.exe $Destination
    return
}
Write-Host "Launching $($installer.FullName) (interactive)"
switch ($installer.Extension) {
    '.msi' { Start-Process msiexec.exe -ArgumentList "/i `"$($installer.FullName)`"" -Wait }
    '.ps1' { & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $installer.FullName }
    default { Start-Process -FilePath $installer.FullName -Wait }
}
Write-Host 'Next: add the lab guests (Install-Collector.ps1 -ExportTargets <csv> lists them), run collection, export the ZIP - see docs/03-discover-collector.md.'
