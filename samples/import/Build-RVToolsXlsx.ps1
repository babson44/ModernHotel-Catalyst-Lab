<#
.SYNOPSIS
    Builds an RVTools-style workbook (RVTools_export_all.xlsx) from the sample CSV files.

.DESCRIPTION
    Azure Catalyst's "VMware inventory (RVTools XLSX)" import expects an .xlsx file with one
    worksheet per RVTools tab. This script combines the CSV versions of those tabs in this folder
    (rvtools-vInfo.csv, rvtools-vHost.csv, ...) into a single workbook with the tab names RVTools uses.
    The vCD tab is derived from vInfo (one disconnected client CD drive per VM).

    Requires the ImportExcel PowerShell module (no Excel installation needed):
        Install-Module ImportExcel -Scope CurrentUser

    With -BundleAiImport the script also creates GrandAzure-inventory-export.zip containing the
    ServiceNow CMDB export plus the estate-context.md context file, for the AI-mapped
    "Inventory exports" import path.

.PARAMETER SourcePath
    Folder containing the rvtools-*.csv files. Defaults to the script folder.

.PARAMETER OutputPath
    Path of the workbook to create. Defaults to RVTools_export_all.xlsx in the script folder.

.PARAMETER BundleAiImport
    Also build the ZIP for the AI-mapped inventory export import.

.EXAMPLE
    ./Build-RVToolsXlsx.ps1
.EXAMPLE
    ./Build-RVToolsXlsx.ps1 -OutputPath C:\LabFiles\RVTools_export_all.xlsx -BundleAiImport
    #>
[CmdletBinding()]
param(
    [string]$SourcePath = $PSScriptRoot,
    [string]$OutputPath = (Join-Path $PSScriptRoot 'RVTools_export_all.xlsx'),
    [switch]$BundleAiImport
)

$ErrorActionPreference = 'Stop'

if (-not (Get-Module -ListAvailable -Name ImportExcel)) {
    throw "The ImportExcel module is required. Install it with: Install-Module ImportExcel -Scope CurrentUser"
}
Import-Module ImportExcel

# Worksheet order follows RVTools. vInfo, vHost, vDatastore, vSnapshot, vPartition and vMemory are
# required by the Azure Catalyst RVTools import; the others are optional but used when present.
$sheets = @('vInfo', 'vCD', 'vUSB', 'vDisk', 'vPartition', 'vMemory', 'vNetwork', 'vSnapshot',
            'vHost', 'vDatastore', 'dvPort')

if (Test-Path $OutputPath) {
    Remove-Item $OutputPath -Force
}

$vInfo = Import-Csv -Path (Join-Path $SourcePath 'rvtools-vInfo.csv')

foreach ($sheet in $sheets) {
    if ($sheet -eq 'vCD') {
        $rows = foreach ($vm in $vInfo) {
            [pscustomobject][ordered]@{
                'VM'               = $vm.VM
                'Powerstate'       = $vm.Powerstate
                'Template'         = $vm.Template
                'Device Node'      = 'IDE 1:0'
                'Connected'        = 'False'
                'Starts Connected' = 'False'
                'Device Type'      = 'Client Device'
                'Datacenter'       = $vm.Datacenter
                'Cluster'          = $vm.Cluster
                'Host'             = $vm.Host
                'VM ID'            = $vm.'VM ID'
                'VM UUID'          = $vm.'VM UUID'
            }
        }
    }
    else {
        $csv = Join-Path $SourcePath "rvtools-$sheet.csv"
        if (-not (Test-Path $csv)) {
            Write-Warning "Skipping $sheet - $csv not found."
            continue
        }
        $rows = Import-Csv -Path $csv
    }

    $rows | Export-Excel -Path $OutputPath -WorksheetName $sheet -AutoSize -FreezeTopRow -BoldTopRow
    Write-Host ("{0,-11} {1,4} rows" -f $sheet, @($rows).Count)
}

Write-Host "Created $OutputPath" -ForegroundColor Green

if ($BundleAiImport) {
    $zip = Join-Path (Split-Path $OutputPath -Parent) 'GrandAzure-inventory-export.zip'
    if (Test-Path $zip) {
        Remove-Item $zip -Force
    }
    Compress-Archive -Path (Join-Path $SourcePath 'cmdb-servicenow-export.csv'),
                           (Join-Path $SourcePath 'estate-context.md') `
                     -DestinationPath $zip
    Write-Host "Created $zip (AI-mapped inventory export + context file)" -ForegroundColor Green
}
