#Requires -Version 5.1
#Requires -RunAsAdministrator
<#
.SYNOPSIS
  Creates the Azure Storage Mover agent VM on the lab Hyper-V host (wave 0: HotelDocs -> Azure Files).
.DESCRIPTION
  Idempotent. Uses the agent image pre-downloaded by the bootstrap (C:\Lab\tools\StorageMoverAgent-HyperV.vhdx.zip) or
  downloads the latest one from the Microsoft Download Center, verifies its SHA256, extracts the VHDX, and creates a
  Generation 1 VM (the only generation the agent supports) on the LabNAT switch. The agent takes an IP from the host's
  DHCP scope (192.168.10.100-199); the script finds it through Hyper-V and prints it. A MAC-based reservation does not
  work: the agent's Ubuntu image identifies itself to DHCP with a DUID, not its MAC. To see the IP later:
    (Get-VMNetworkAdapter -VMName sm-agent01).IPAddresses     or  Hyper-V Manager > sm-agent01 > Networking tab
  Registration stays manual because it needs your interactive Azure sign-in:
    ssh admin@<ip>   (default password admin - you are forced to change it)  ->  4) Register
  See docs/12-files-to-azure-files.md.
.EXAMPLE
  .\New-StorageMoverAgent.ps1
.EXAMPLE
  .\New-StorageMoverAgent.ps1 -Remove     # delete the VM and its disk (unregister it in Azure first)
#>
[CmdletBinding()]
param(
    [string]$Name = 'sm-agent01',
    [ValidateRange(2, 16)][int]$Cpu = 4,
    [ValidateRange(4, 64)][int]$MemoryGB = 8,
    [string]$MacAddress = '00155D0A0A64',
    [string]$SwitchName = 'LabNAT',
    [switch]$Remove,
    # Only download (and verify) the agent image into C:\Lab\tools. Used by the bootstrap Tools phase.
    [switch]$DownloadOnly
)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$labRoot = 'C:\Lab'
$scope = '192.168.10.0'
$detailsPage = 'https://www.microsoft.com/en-us/download/details.aspx?id=104590'   # target of https://aka.ms/StorageMover/agent
$fallbackZip = 'https://download.microsoft.com/download/9b55b40c-962d-4368-aee3-fa031b628d4d/AzureStorageMover_4.1.1069_amd64_Hyper-V.vhdx.zip'

function Write-Step([string]$m) { Write-Output ('{0} {1}' -f (Get-Date -Format 'HH:mm:ss'), $m) }

function Get-DataRoot {
    $statePath = Join-Path $labRoot 'state.json'
    if (Test-Path $statePath) {
        $s = Get-Content $statePath -Raw | ConvertFrom-Json
        if ($s.PSObject.Properties['DataRoot'] -and $s.DataRoot) { return [string]$s.DataRoot }
    }
    $d = Get-Volume | Where-Object { $_.DriveLetter -and $_.DriveType -eq 'Fixed' -and $_.DriveLetter -ne 'C' } |
        Sort-Object SizeRemaining -Descending | Select-Object -First 1
    if ($d) { return "$($d.DriveLetter):\Lab" }
    return 'C:\Lab\data'
}

function Get-AgentZipUrl {
    try {
        $html = (Invoke-WebRequest -Uri $detailsPage -UseBasicParsing -UserAgent 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)').Content
        $m = [regex]::Matches($html, 'https://download\.microsoft\.com/[^"\\ ]+_Hyper-V\.vhdx\.zip(?=["\\ ])') | Select-Object -First 1
        if ($m) { return $m.Value }
    }
    catch { Write-Step "Could not read the download page ($($_.Exception.Message)); using the known link." }
    return $fallbackZip
}

function Save-AgentImage {
    $tools = Join-Path $labRoot 'tools'
    New-Item -ItemType Directory -Path $tools -Force | Out-Null
    $zip = Join-Path $tools 'StorageMoverAgent-HyperV.vhdx.zip'
    if (-not (Test-Path $zip) -or (Get-Item $zip).Length -lt 500MB) {
        $url = Get-AgentZipUrl
        Write-Step "Downloading $url"
        & curl.exe -sSfL --retry 3 -o "$zip.partial" $url
        if ($LASTEXITCODE -ne 0) { throw "Download failed (curl exit $LASTEXITCODE): $url" }
        Move-Item "$zip.partial" $zip -Force
        try {
            $expected = ((Invoke-WebRequest -Uri "$url.sha256" -UseBasicParsing).Content -split '\s+')[0].Trim().ToUpper()
            $actual = (Get-FileHash $zip -Algorithm SHA256).Hash
            if ($expected -match '^[0-9A-F]{64}$' -and $expected -ne $actual) { Remove-Item $zip -Force; throw "SHA256 mismatch for $zip" }
            Write-Step 'SHA256 verified.'
        }
        catch { if ($_.Exception.Message -like 'SHA256 mismatch*') { throw } ; Write-Step "SHA256 not checked: $($_.Exception.Message)" }
    }
    else { Write-Step "Using pre-downloaded image $zip" }
    $script:AgentZip = $zip
}

if ($DownloadOnly) { Save-AgentImage; return }

$vmDir = Join-Path (Get-DataRoot) "vms\$Name"

if ($Remove) {
    if (Get-VM -Name $Name -ErrorAction SilentlyContinue) {
        Stop-VM -Name $Name -TurnOff -Force -ErrorAction SilentlyContinue
        Remove-VM -Name $Name -Force
        Write-Step "Removed VM $Name."
    }
    Remove-Item $vmDir -Recurse -Force -ErrorAction SilentlyContinue
    # Reservation created by an earlier build of this script.
    Get-DhcpServerv4Reservation -ScopeId $scope -ErrorAction SilentlyContinue | Where-Object { $_.Name -eq $Name } |
        Remove-DhcpServerv4Reservation -ErrorAction SilentlyContinue
    Write-Step 'Done. A removed agent cannot be re-registered: recreate the VM from a fresh image if you need one again.'
    return
}

$existing = Get-VM -Name $Name -ErrorAction SilentlyContinue
if ($existing) {
    if ($existing.State -ne 'Running') { Start-VM -Name $Name }
    Write-Step "$Name already exists ($((Get-VM -Name $Name).State))."
}
else {
    # 1. Image: pre-downloaded by the bootstrap, otherwise download now (~1.8 GB).
    New-Item -ItemType Directory -Path $vmDir -Force | Out-Null
    Save-AgentImage
    $zip = $script:AgentZip

    # 2. Extract the disk into the VM folder.
    $disk = Get-ChildItem $vmDir -Include '*.vhdx', '*.vhd' -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $disk) {
        Write-Step "Extracting agent disk to $vmDir"
        & tar.exe -xf $zip -C $vmDir
        if ($LASTEXITCODE -ne 0) { Expand-Archive -Path $zip -DestinationPath $vmDir -Force }
        $disk = Get-ChildItem $vmDir -Include '*.vhdx', '*.vhd' -Recurse | Sort-Object Length -Descending | Select-Object -First 1
        if (-not $disk) { throw "No VHD/VHDX found in $zip" }
    }

    # 3. Generation 1 VM (the agent image does not boot as Generation 2).
    Write-Step "Creating VM $Name ($Cpu vCPU, $MemoryGB GB, switch $SwitchName)"
    New-VM -Name $Name -Generation 1 -MemoryStartupBytes ([int64]$MemoryGB * 1GB) -VHDPath $disk.FullName -SwitchName $SwitchName -Path (Split-Path $vmDir) | Out-Null
    Set-VMProcessor -VMName $Name -Count $Cpu
    Set-VMMemory -VMName $Name -DynamicMemoryEnabled $false
    Set-VMNetworkAdapter -VMName $Name -StaticMacAddress $MacAddress
    Set-VM -Name $Name -AutomaticCheckpointsEnabled $false -AutomaticStartAction Start -AutomaticStartDelay 240 -AutomaticStopAction ShutDown `
        -Notes 'Azure Storage Mover agent - register with: ssh admin@<ip> -> 4) Register (docs/12-files-to-azure-files.md)'
    Start-VM -Name $Name
}

# 4. Find the agent's IP (reported by Hyper-V integration services) and wait for SSH. First boot can take ~10 min.
function Test-Ssh([string]$ip) {
    $c = New-Object Net.Sockets.TcpClient
    try { return $c.ConnectAsync($ip, 22).Wait(3000) } catch { return $false } finally { $c.Dispose() }
}
$IPAddress = $null
$deadline = (Get-Date).AddMinutes(20)
while (-not $IPAddress -and (Get-Date) -lt $deadline) {
    $ips = @((Get-VMNetworkAdapter -VMName $Name).IPAddresses | Where-Object { $_ -match '^\d+\.\d+\.\d+\.\d+$' } | Sort-Object { [version]$_ } -Descending)
    $IPAddress = $ips | Where-Object { Test-Ssh $_ } | Select-Object -First 1
    if (-not $IPAddress) { Start-Sleep -Seconds 20 }
}
if ($IPAddress) { Write-Step "Agent $Name is up at $IPAddress (SSH reachable)." }
else {
    $IPAddress = '<agent-ip>'
    Write-Step "Agent $Name has no reachable IP yet - it can take a few more minutes on first boot. Then run: (Get-VMNetworkAdapter -VMName $Name).IPAddresses"
}

Write-Output @"

NEXT (manual - needs your Azure sign-in):
  1. On the host:  ssh admin@$IPAddress      (default password: admin -> you must set a new one; note it down)
  2. Choose  4) Register  and answer:
       Azure region            the Storage Mover's region (for example eastus2)
       Private Link Scope      leave empty
       Subscription ID / Resource group / Storage mover name   from Deploy-WaveTargets.ps1 -Wave 0 output
       Agent name              $Name
  3. Open the device-code URL on your PC, sign in, and wait for 'Registration successful'.
  4. Azure portal > Storage Mover > Registered agents > $Name = Online.
"@
