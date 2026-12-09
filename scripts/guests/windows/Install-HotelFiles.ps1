#Requires -Version 5.1
<#
.SYNOPSIS
  Creates the HotelDocs SMB share on hotel-files with generated sample documents (Azure Files / Storage Mover scenario).
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$AdminUsername,
    [string]$SharePath = 'C:\Shares\HotelDocs',
    [string]$ShareName = 'HotelDocs'
)
$ErrorActionPreference = 'Stop'

Install-WindowsFeature -Name FS-FileServer | Out-Null

$folders = 'Contracts', 'Finance\Invoices', 'Finance\Reports', 'HR\Policies', 'Housekeeping\Checklists', 'Marketing\Brochures', 'Operations\Night-Audit', 'Events\Banquets'
foreach ($f in $folders) { New-Item -ItemType Directory -Path (Join-Path $SharePath $f) -Force | Out-Null }

$rand = New-Object System.Random 4242
$suppliers = 'Contoso Linen', 'Fabrikam Foods', 'Northwind Beverages', 'Litware HVAC', 'Tailspin Travel', 'Woodgrove Laundry'
$start = Get-Date '2023-01-01'
for ($i = 1; $i -le 120; $i++) {
    $d = $start.AddDays($i * 7)
    $s = $suppliers[$rand.Next($suppliers.Count)]
    $amount = [math]::Round(200 + $rand.NextDouble() * 9800, 2)
    $file = Join-Path $SharePath ("Finance\Invoices\INV-{0:yyyyMMdd}-{1:D4}.txt" -f $d, $i)
    if (-not (Test-Path $file)) {
        Set-Content -Path $file -Encoding UTF8 -Value @"
Grand Azure Hotel - Supplier invoice
Invoice:  INV-$($d.ToString('yyyyMMdd'))-$('{0:D4}' -f $i)
Supplier: $s
Date:     $($d.ToString('yyyy-MM-dd'))
Amount:   USD $amount
Status:   $(if ($rand.Next(4) -eq 0) { 'Open' } else { 'Paid' })
"@
        (Get-Item $file).LastWriteTime = $d
    }
}
for ($m = 1; $m -le 24; $m++) {
    $d = $start.AddMonths($m - 1)
    $file = Join-Path $SharePath ("Finance\Reports\occupancy-{0:yyyy-MM}.csv" -f $d)
    if (-not (Test-Path $file)) {
        $lines = @('date,rooms_available,rooms_sold,occupancy_pct,adr_usd,revpar_usd')
        for ($day = 0; $day -lt [DateTime]::DaysInMonth($d.Year, $d.Month); $day++) {
            $sold = 60 + $rand.Next(60); $adr = [math]::Round(110 + $rand.NextDouble() * 90, 2)
            $lines += '{0:yyyy-MM-dd},120,{1},{2:N1},{3},{4:N2}' -f $d.AddDays($day), $sold, ($sold / 1.2), $adr, ($adr * $sold / 120)
        }
        Set-Content -Path $file -Value $lines -Encoding UTF8
        (Get-Item $file).LastWriteTime = $d.AddMonths(1)
    }
}
$docs = @{
    'HR\Policies\employee-handbook.txt'               = 'Grand Azure Hotel employee handbook (sample). Shifts, uniforms, guest privacy, PCI rules for front desk.'
    'HR\Policies\data-retention-policy.txt'           = 'Guest records are retained for 7 years. Card data is never stored on file shares.'
    'Housekeeping\Checklists\standard-room.txt'       = "1. Strip linen`r`n2. Bathroom`r`n3. Minibar count`r`n4. Vacuum`r`n5. Final inspection"
    'Housekeeping\Checklists\suite.txt'               = 'Suite checklist: standard room + living area + welcome amenity.'
    'Operations\Night-Audit\night-audit-procedure.txt'= 'Run end-of-day in the front-desk app at 03:00, export the occupancy report to Finance\Reports.'
    'Marketing\Brochures\summer-offer.html'           = '<html><body><h1>Grand Azure Hotel - Summer offer</h1><p>Stay 3 nights, pay 2.</p></body></html>'
    'Events\Banquets\wedding-package.txt'             = 'Wedding package: ballroom, 120 guests, 3-course dinner, bridal suite.'
    'Contracts\linen-service-agreement.txt'           = 'Service agreement between Grand Azure Hotel and Contoso Linen (sample, not a real contract).'
}
foreach ($k in $docs.Keys) {
    $p = Join-Path $SharePath $k
    if (-not (Test-Path $p)) { Set-Content -Path $p -Value $docs[$k] -Encoding UTF8 }
}

# Share: local admin full control, everyone read (demo data only).
$admin = "$env:COMPUTERNAME\$AdminUsername"
if (-not (Get-SmbShare -Name $ShareName -ErrorAction SilentlyContinue)) {
    New-SmbShare -Name $ShareName -Path $SharePath -FullAccess $admin, 'BUILTIN\Administrators' -ReadAccess 'Everyone' -Description 'Grand Azure Hotel documents (lab sample data)' | Out-Null
}
icacls.exe $SharePath /grant 'Everyone:(OI)(CI)RX' /Q | Out-Null
Enable-NetFirewallRule -DisplayGroup 'File and Printer Sharing' -ErrorAction SilentlyContinue

$count = (Get-ChildItem $SharePath -Recurse -File).Count
$size = [math]::Round(((Get-ChildItem $SharePath -Recurse -File | Measure-Object Length -Sum).Sum / 1KB), 1)
"Share \\$env:COMPUTERNAME\$ShareName ready: $count files, $size KB"
