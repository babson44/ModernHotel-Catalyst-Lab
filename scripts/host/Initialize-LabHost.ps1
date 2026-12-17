#Requires -Version 5.1
#Requires -RunAsAdministrator
<#
.SYNOPSIS
  Builds the ModernHotel Catalyst Lab nested "on-premises" estate on an Azure Hyper-V host.

.DESCRIPTION
  -Mode Register  (run by the Custom Script Extension)
      Copies the lab scripts to C:\Lab\scripts, writes non-secret config to C:\Lab\config.json and registers the SYSTEM
      scheduled task 'ModernHotelLabBootstrap' (at startup + now). Returns in seconds so the extension never times out.

  -Mode Run       (run by the scheduled task; safe to re-run at any time)
      Idempotent, resumable state machine. State: C:\Lab\state.json, logs: C:\Lab\logs\<Phase>.log,
      human-readable summary: C:\Lab\LAB-STATUS.md.

      Disk -> HyperV (reboot) -> Network -> Secrets -> Media -> GuestDisks -> GuestVMs -> WaitGuests -> Workloads
           -> SmokeTest -> Appliance -> Tools -> Finalize

      Critical phases (Disk..GuestVMs) stop the run when they fail after 3 attempts; later phases record a Warning
      and continue so that a single failing workload never blocks the rest of the lab.

  Resume after fixing a problem:   Start-ScheduledTask -TaskName ModernHotelLabBootstrap
  Re-run a single phase:           .\Initialize-LabHost.ps1 -Mode Run -ResetPhase Workloads
  Re-install one guest's workload: .\Initialize-LabHost.ps1 -Mode Run -ResetPhase Workloads -Guest hotel-sql

.NOTES
  No secret is written to disk in clear text: the admin password and generated DB passwords live in Key Vault and are
  read through the VM's managed identity whenever needed. The only exception is the Windows unattend.xml injected into
  each guest disk before first boot (base64-encoded, deleted by SetupComplete.cmd and Initialize-Guest.ps1).
#>
[CmdletBinding()]
param(
    [ValidateSet('Register', 'Run')][string]$Mode = 'Run',
    [string]$KeyVaultName,
    [string]$AdminUsername,
    [string]$AppReleaseRepo,
    [string]$AppReleaseTag,
    [ValidateSet('', 'Disk', 'HyperV', 'Network', 'Secrets', 'Media', 'GuestDisks', 'GuestVMs', 'WaitGuests', 'Workloads', 'SmokeTest', 'Appliance', 'Tools', 'Finalize')]
    [string]$ResetPhase = '',
    # With -ResetPhase Workloads: only reinstall these guests (e.g. hotel-sql). Default: all guests.
    [string[]]$Guest = @()
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$LabRoot = 'C:\Lab'
$TaskName = 'ModernHotelLabBootstrap'

# ================================================================================================================
# Register mode
# ================================================================================================================
if ($Mode -eq 'Register') {
    foreach ($p in 'KeyVaultName', 'AdminUsername', 'AppReleaseRepo', 'AppReleaseTag') {
        if (-not (Get-Variable -Name $p -ValueOnly)) { throw "Parameter -$p is required in Register mode." }
    }
    foreach ($d in $LabRoot, "$LabRoot\scripts", "$LabRoot\logs", "$LabRoot\tools", "$LabRoot\keys") {
        New-Item -ItemType Directory -Path $d -Force | Out-Null
    }
    # Lock down C:\Lab: SYSTEM + Administrators only (logs, SSH key and state live here).
    icacls.exe $LabRoot /inheritance:r /grant:r 'SYSTEM:(OI)(CI)F' 'Administrators:(OI)(CI)F' | Out-Null

    Get-ChildItem -Path $PSScriptRoot -File | Where-Object { $_.Extension -in '.ps1', '.psm1', '.psd1', '.sh' } |
        Copy-Item -Destination "$LabRoot\scripts" -Force

    [ordered]@{
        KeyVaultName   = $KeyVaultName
        AdminUsername  = $AdminUsername
        AppReleaseRepo = $AppReleaseRepo
        AppReleaseTag  = $AppReleaseTag
        RegisteredUtc  = (Get-Date).ToUniversalTime().ToString('o')
    } | ConvertTo-Json | Set-Content -Path "$LabRoot\config.json" -Encoding UTF8

    $action = New-ScheduledTaskAction -Execute 'powershell.exe' `
        -Argument "-NoProfile -ExecutionPolicy Bypass -File `"$LabRoot\scripts\Initialize-LabHost.ps1`" -Mode Run"
    $trigger = New-ScheduledTaskTrigger -AtStartup
    $trigger.Delay = 'PT1M'
    $principal = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
    $settings = New-ScheduledTaskSettingsSet -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew `
        -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable
    Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Force | Out-Null
    Start-ScheduledTask -TaskName $TaskName
    Add-Content -Path "$LabRoot\logs\bootstrap.log" -Value ("{0} [INFO] [Register] Task {1} registered and started." -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $TaskName)
    Write-Output "Registered and started scheduled task $TaskName. Progress: $LabRoot\LAB-STATUS.md and $LabRoot\logs."
    exit 0
}

# ================================================================================================================
# Run mode
# ================================================================================================================
Import-Module (Join-Path $LabRoot 'scripts\LabCommon.psm1') -Force -DisableNameChecking

$mutex = New-Object System.Threading.Mutex($false, 'Global\ModernHotelLabBootstrap')
if (-not $mutex.WaitOne(0)) { Write-Output 'Another bootstrap run is in progress; exiting.'; exit 0 }

$Manifest = Get-LabManifest
$Config = Get-LabConfig
$State = Get-LabState

$PhaseOrder = @(
    @{ Name = 'Disk';       Critical = $true }
    @{ Name = 'HyperV';     Critical = $true }
    @{ Name = 'Network';    Critical = $true }
    @{ Name = 'Secrets';    Critical = $true }
    @{ Name = 'Media';      Critical = $true }
    @{ Name = 'GuestDisks'; Critical = $true }
    @{ Name = 'GuestVMs';   Critical = $true }
    @{ Name = 'WaitGuests'; Critical = $false }
    @{ Name = 'Workloads';  Critical = $false }
    @{ Name = 'SmokeTest';  Critical = $false }
    @{ Name = 'Appliance';  Critical = $false }
    @{ Name = 'Tools';      Critical = $false }
    @{ Name = 'Finalize';   Critical = $false }
)

function Save-State { Save-LabState -State $script:State }

function Get-GuestState {
    param([string]$Name)
    if (-not $script:State.Guests.ContainsKey($Name)) { $script:State.Guests[$Name] = @{} }
    return $script:State.Guests[$Name]
}

function Update-StatusFile {
    $statusScript = Join-Path $LabRoot 'scripts\Get-LabStatus.ps1'
    try {
        if (Test-Path $statusScript) { & $statusScript -OutputPath (Join-Path $LabRoot 'LAB-STATUS.md') -SkipChecks | Out-Null }
    }
    catch { Write-LabLog "Could not refresh LAB-STATUS.md: $($_.Exception.Message)" -Level WARN }
}

function Get-DataRoot { [string]$script:State['DataRoot'] }
function Get-MediaPath { param([string]$File) Join-Path (Join-Path (Get-DataRoot) 'media') $File }
function Get-ArtifactPath { param([string]$File) Join-Path (Join-Path (Get-DataRoot) 'artifacts') $File }
function Get-GuestVhdPath { param([string]$Name) Join-Path (Join-Path (Get-DataRoot) "vms\$Name") "$Name.vhdx" }
function Get-AdminPassword { Get-LabSecret -VaultName $Config.KeyVaultName -Name 'lab-admin-password' }

# ----------------------------------------------------------------------------------------------------------------
# Phase: Disk - initialise the data disk (LUN 0) that holds media and guest VHDXs
# ----------------------------------------------------------------------------------------------------------------
function Invoke-PhaseDisk {
    $vol = Get-Volume -FileSystemLabel 'LabData' -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $vol) {
        # Prefer an untouched RAW disk; on resume (reboot mid-initialisation) fall back to the largest non-boot data disk.
        # 'NVMe Direct Disk' = local temp disk of d-sizes on v6 hardware: it arrives RAW but is wiped on deallocation.
        $disk = Get-Disk | Where-Object { $_.PartitionStyle -eq 'RAW' -and $_.FriendlyName -notlike '*NVMe Direct*' } | Sort-Object Size -Descending | Select-Object -First 1
        if (-not $disk) {
            # Never touch the Azure temporary (resource) disk on *d* sizes.
            $disk = Get-Disk | Where-Object { -not $_.IsBoot -and -not $_.IsSystem -and $_.BusType -ne 'File Backed Virtual' -and $_.FriendlyName -notlike '*NVMe Direct*' -and $_.Size -ge 100GB } |
                Where-Object { -not (Get-Partition -DiskNumber $_.Number -ErrorAction SilentlyContinue | Get-Volume -ErrorAction SilentlyContinue |
                        Where-Object { $_.FileSystemLabel -eq 'Temporary Storage' -or ($_.DriveLetter -and (Test-Path "$($_.DriveLetter):\DATALOSS_WARNING_README.txt")) }) } |
                Sort-Object Size -Descending | Select-Object -First 1
        }
        if (-not $disk) { throw 'No data disk found. The host needs an empty managed data disk at LUN 0.' }
        if ($disk.IsOffline) { Set-Disk -Number $disk.Number -IsOffline $false }
        if ($disk.IsReadOnly) { Set-Disk -Number $disk.Number -IsReadOnly $false }
        if ($disk.PartitionStyle -eq 'RAW') {
            Write-LabLog ("Initialising disk {0} ({1:N0} GB)" -f $disk.Number, ($disk.Size / 1GB))
            Initialize-Disk -Number $disk.Number -PartitionStyle GPT
        }
        $part = Get-Partition -DiskNumber $disk.Number -ErrorAction SilentlyContinue | Where-Object { $_.Type -eq 'Basic' } | Sort-Object Size -Descending | Select-Object -First 1
        if (-not $part) {
            $letter = 'F'
            if (Get-PSDrive -Name F -ErrorAction SilentlyContinue) { $letter = Get-LabFreeDriveLetter }
            $part = New-Partition -DiskNumber $disk.Number -UseMaximumSize -DriveLetter $letter
        }
        elseif (-not $part.DriveLetter -or $part.DriveLetter -eq [char]0) {
            $part | Set-Partition -NewDriveLetter (Get-LabFreeDriveLetter)
            $part = Get-Partition -DiskNumber $disk.Number -PartitionNumber $part.PartitionNumber
        }
        $vol = $part | Get-Volume
        if (-not $vol.FileSystem -or $vol.FileSystem -eq 'RAW') {
            Write-LabLog "Formatting partition $($part.PartitionNumber) on disk $($disk.Number)"
            $vol = Format-Volume -Partition $part -FileSystem NTFS -AllocationUnitSize 65536 -NewFileSystemLabel 'LabData' -Confirm:$false
        }
        elseif ($vol.FileSystemLabel -ne 'LabData') {
            if ($vol.FileSystemLabel) { throw "Disk $($disk.Number) already has volume '$($vol.FileSystemLabel)'; refusing to reuse it as LabData." }
            Set-Volume -DriveLetter $vol.DriveLetter -NewFileSystemLabel 'LabData'
            $vol = Get-Volume -DriveLetter $vol.DriveLetter
        }
    }
    $dataRoot = '{0}:\{1}' -f $vol.DriveLetter, $Manifest.DataFolder
    foreach ($d in 'media', 'artifacts', 'base', 'vms', 'appliance') { New-Item -ItemType Directory -Path (Join-Path $dataRoot $d) -Force | Out-Null }
    $script:State['DataRoot'] = $dataRoot
    # Real-time scanning of multi-GB VHDX/ISO files slows the build dramatically.
    try { Add-MpPreference -ExclusionPath $dataRoot -ErrorAction Stop } catch { Write-LabLog "Defender exclusion not set: $($_.Exception.Message)" -Level WARN }
    Write-LabLog "Data root: $dataRoot" -Level OK
}

# ----------------------------------------------------------------------------------------------------------------
# Phase: HyperV - roles + reboot, then verify the hypervisor is running (nested virtualization)
# ----------------------------------------------------------------------------------------------------------------
function Invoke-PhaseHyperV {
    $features = 'Hyper-V', 'Hyper-V-PowerShell', 'RSAT-Hyper-V-Tools', 'DNS', 'RSAT-DNS-Server', 'DHCP', 'RSAT-DHCP'
    $missing = @($features | Where-Object { -not (Get-WindowsFeature -Name $_).Installed })
    if ($missing.Count -gt 0) {
        Write-LabLog "Installing Windows features: $($missing -join ', ')"
        $r = Install-WindowsFeature -Name $missing -IncludeManagementTools
        if (-not $r.Success) { throw "Install-WindowsFeature failed: $($r.ExitCode)" }
        if ([string]$r.RestartNeeded -ne 'No') {
            $count = 0; if ($script:State.ContainsKey('HyperVReboots')) { $count = [int]$script:State['HyperVReboots'] }
            if ($count -ge 3) { throw 'Hyper-V still requires a restart after 3 reboots.' }
            $script:State['HyperVReboots'] = $count + 1
            return 'Reboot'
        }
    }
    $cs = Get-CimInstance Win32_ComputerSystem
    if (-not $cs.HypervisorPresent) {
        $count = 0; if ($script:State.ContainsKey('HyperVReboots')) { $count = [int]$script:State['HyperVReboots'] }
        if ($count -lt 2) { $script:State['HyperVReboots'] = $count + 1; return 'Reboot' }
        throw 'The hypervisor is not running. Use a VM size that supports nested virtualization (e.g. Standard_E16s_v5) with security type Standard (not Trusted Launch).'
    }
    Start-Service vmms -ErrorAction SilentlyContinue
    Get-Service vmms | Where-Object Status -ne 'Running' | ForEach-Object { throw 'Hyper-V Virtual Machine Management service is not running.' }
    Set-VMHost -VirtualHardDiskPath (Join-Path (Get-DataRoot) 'vms') -VirtualMachinePath (Join-Path (Get-DataRoot) 'vms') -EnableEnhancedSessionMode $true
    Write-LabLog 'Hyper-V is running.' -Level OK
}

# ----------------------------------------------------------------------------------------------------------------
# Phase: Network - internal switch, WinNAT, DNS zone + forwarder, DHCP (appliance), host WinRM
# ----------------------------------------------------------------------------------------------------------------
function Invoke-PhaseNetwork {
    $n = $Manifest.Network
    $suffix = $Manifest.DomainSuffix
    if (-not (Get-VMSwitch -Name $n.SwitchName -ErrorAction SilentlyContinue)) {
        New-VMSwitch -Name $n.SwitchName -SwitchType Internal | Out-Null
        Write-LabLog "Created internal switch $($n.SwitchName)"
    }
    $alias = "vEthernet ($($n.SwitchName))"
    $ifIndex = (Get-NetAdapter -Name $alias).ifIndex
    if (-not (Get-NetIPAddress -IPAddress $n.Gateway -ErrorAction SilentlyContinue)) {
        Get-NetIPAddress -InterfaceIndex $ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue | Remove-NetIPAddress -Confirm:$false -ErrorAction SilentlyContinue
        New-NetIPAddress -IPAddress $n.Gateway -PrefixLength $n.PrefixLength -InterfaceIndex $ifIndex | Out-Null
    }
    $prefix = "$($n.Prefix)/$($n.PrefixLength)"
    if (-not (Get-NetNat -Name $n.NatName -ErrorAction SilentlyContinue)) {
        New-NetNat -Name $n.NatName -InternalIPInterfaceAddressPrefix $prefix | Out-Null
        Write-LabLog "Created NAT $($n.NatName) for $prefix"
    }

    # DNS: authoritative for modernhotel.lab, forwards everything else to Azure DNS (168.63.129.16) so guests
    # resolve Azure endpoints exactly like the host does. Listens only on the lab network.
    if (-not (Get-DnsServerZone -Name $suffix -ErrorAction SilentlyContinue)) {
        Add-DnsServerPrimaryZone -Name $suffix -ZoneFile "$suffix.dns" | Out-Null
    }
    $records = @(@{ Name = 'labhost'; IP = $n.Gateway }, @{ Name = $Manifest.Appliance.Name; IP = $Manifest.Appliance.IP })
    foreach ($g in $Manifest.Guests) { $records += @{ Name = $g.Name; IP = $g.IP } }
    foreach ($r in $records) {
        if (-not (Get-DnsServerResourceRecord -ZoneName $suffix -Name $r.Name -RRType A -ErrorAction SilentlyContinue)) {
            Add-DnsServerResourceRecordA -ZoneName $suffix -Name $r.Name -IPv4Address $r.IP
        }
    }
    Set-DnsServerForwarder -IPAddress $n.DnsForwarder -UseRootHint $false
    & dnscmd.exe /ResetListenAddresses $n.Gateway | Out-Null
    Restart-Service DNS

    # DHCP (only the appliance uses it; all lab guests have static IPs). Binds to the internal switch only.
    Set-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\ServerManager\Roles\12' -Name ConfigurationState -Value 2 -ErrorAction SilentlyContinue
    if (-not (Get-DhcpServerv4Scope -ScopeId $n.Prefix -ErrorAction SilentlyContinue)) {
        Add-DhcpServerv4Scope -Name 'LabNAT' -StartRange $n.DhcpStart -EndRange $n.DhcpEnd -SubnetMask 255.255.255.0 -State Active
    }
    else {
        # Resume after an older/partial run: make sure the scope range still covers the appliance reservation.
        Set-DhcpServerv4Scope -ScopeId $n.Prefix -StartRange $n.DhcpStart -EndRange $n.DhcpEnd -ErrorAction SilentlyContinue
    }
    if ($n.DhcpExcludeStart -and -not (Get-DhcpServerv4ExclusionRange -ScopeId $n.Prefix -ErrorAction SilentlyContinue | Where-Object { [string]$_.StartRange -eq $n.DhcpExcludeStart })) {
        Add-DhcpServerv4ExclusionRange -ScopeId $n.Prefix -StartRange $n.DhcpExcludeStart -EndRange $n.DhcpExcludeEnd
    }
    Set-DhcpServerv4OptionValue -ScopeId $n.Prefix -Router $n.Gateway -DnsServer $n.Gateway -DnsDomain $suffix -Force
    $mac = ($Manifest.Appliance.MacAddress -replace '(..)(?!$)', '$1-')
    if (-not (Get-DhcpServerv4Reservation -ScopeId $n.Prefix -ErrorAction SilentlyContinue | Where-Object IPAddress -eq $Manifest.Appliance.IP)) {
        Add-DhcpServerv4Reservation -ScopeId $n.Prefix -IPAddress $Manifest.Appliance.IP -ClientId $mac -Name $Manifest.Appliance.Name
    }
    Get-DhcpServerv4Binding | ForEach-Object {
        Set-DhcpServerv4Binding -InterfaceAlias $_.InterfaceAlias -BindingState ($_.InterfaceAlias -eq $alias) -ErrorAction SilentlyContinue
    }
    Restart-Service DHCPServer

    # Host name resolution for lab names (the host itself keeps using Azure DNS on its NIC).
    $hostsFile = "$env:SystemRoot\System32\drivers\etc\hosts"
    $hosts = Get-Content $hostsFile -ErrorAction SilentlyContinue
    foreach ($r in $records) {
        $line = "{0}`t{1} {1}.{2}" -f $r.IP, $r.Name, $suffix
        if (-not ($hosts | Where-Object { $_ -match "\s$([regex]::Escape($r.Name))(\s|$)" })) { Add-Content -Path $hostsFile -Value $line }
    }

    # WinRM on the host: required for appliance discovery of the Hyper-V host (appliance is on the lab subnet).
    Enable-PSRemoting -Force -SkipNetworkProfileCheck | Out-Null
    Set-NetConnectionProfile -InterfaceAlias $alias -NetworkCategory Private -ErrorAction SilentlyContinue
    Write-LabLog 'Lab network ready (switch, NAT, DNS, DHCP, WinRM).' -Level OK
}

# ----------------------------------------------------------------------------------------------------------------
# Phase: Secrets - verify Key Vault access and generate app DB passwords (stored only in Key Vault)
# ----------------------------------------------------------------------------------------------------------------
function Invoke-PhaseSecrets {
    $null = Get-AdminPassword
    $null = Get-OrCreateLabSecret -VaultName $Config.KeyVaultName -Name 'hotel-sql-app-password'
    $null = Get-OrCreateLabSecret -VaultName $Config.KeyVaultName -Name 'loyalty-pg-app-password'
    Write-LabLog "Key Vault $($Config.KeyVaultName) reachable; app secrets present." -Level OK
}

# ----------------------------------------------------------------------------------------------------------------
# Phase: Media - parallel downloads (critical: OS media; others are retried later by the consuming phase)
# ----------------------------------------------------------------------------------------------------------------
function Get-MediaItem {
    param([string]$Key)
    $m = $Manifest.Media[$Key]
    $sha = ''; if ($m.ContainsKey('Sha256')) { $sha = $m.Sha256 }
    @{ Urls = $m.Urls; Destination = (Get-MediaPath $m.File); MinBytes = [long]$m.MinBytes; Sha256 = $sha }
}

function Get-ReleaseItem {
    param([string]$Asset)
    @{ Urls = @(Get-LabReleaseAssetUrl -Asset $Asset); Destination = (Get-ArtifactPath $Asset); MinBytes = 100; Sha256 = '' }
}

function Invoke-PhaseMedia {
    $critical = @((Get-MediaItem 'WindowsServer2016'), (Get-MediaItem 'Ubuntu2204'), (Get-MediaItem 'QemuImg'))
    $optional = @((Get-MediaItem 'SqlExpress'), (Get-MediaItem 'DotNet48'))
    if ($Manifest.Appliance.Enabled) { $optional += Get-MediaItem 'Appliance' }
    foreach ($a in $Manifest.ReleaseAssets) { $optional += Get-ReleaseItem $a }

    $results = Start-LabParallelDownload -Items ($critical + $optional)
    foreach ($c in $critical) { if (-not $results[$c.Destination]) { throw "Critical media download failed: $($c.Destination)" } }
    $failed = @($optional | Where-Object { -not $results[$_.Destination] } | ForEach-Object { Split-Path $_.Destination -Leaf })
    if ($failed.Count -gt 0) {
        Write-LabLog "Optional downloads failed (will be retried by later phases): $($failed -join ', ')" -Level WARN
        if ($failed | Where-Object { $Manifest.ReleaseAssets -contains $_ }) {
            Write-LabLog "Release assets missing - has release '$($Config.AppReleaseTag)' been published in $($Config.AppReleaseRepo)?" -Level WARN
        }
    }
    try { $null = Get-SqlInstaller } catch { Write-LabLog "SQL Express media not ready yet: $($_.Exception.Message)" -Level WARN }
}

function Get-SqlInstaller {
    <# Downloads the SQL Express package directly; falls back to the SSEI bootstrapper (which crashes as SYSTEM). #>
    $dir = Get-MediaPath 'sql'
    $existing = Get-ChildItem -Path $dir -Filter 'SQLEXPR*_x64_ENU.exe' -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($existing) { return $existing.FullName }
    try { return (Get-RequiredFile -MediaKey 'SqlExpress') }
    catch { Write-LabLog "Direct SQL Express download failed ($($_.Exception.Message)); trying the bootstrapper." -Level WARN }
    $item = Get-MediaItem 'SqlExpressSsei'
    Invoke-LabDownload -Urls $item.Urls -Destination $item.Destination -MinBytes $item.MinBytes | Out-Null
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
    Write-LabLog 'Running SQL Server Express bootstrapper to download the Core package.'
    $p = Start-Process -FilePath $item.Destination -ArgumentList "/ACTION=Download /MEDIAPATH=`"$dir`" /MEDIATYPE=Core /QUIET" -Wait -PassThru
    $existing = Get-ChildItem -Path $dir -Filter 'SQLEXPR*_x64_ENU.exe' -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $existing) { throw "SQL Express bootstrapper did not produce SQLEXPR_x64_ENU.exe (exit $($p.ExitCode))." }
    Write-LabLog "SQL Express package: $($existing.FullName)" -Level OK
    return $existing.FullName
}

function Get-RequiredFile {
    <# Returns a media/artifact path, re-downloading if a previous attempt failed. #>
    param([string]$MediaKey, [string]$Asset)
    if ($MediaKey) { $i = Get-MediaItem $MediaKey } else { $i = Get-ReleaseItem $Asset }
    Invoke-LabDownload -Urls $i.Urls -Destination $i.Destination -MinBytes $i.MinBytes -Sha256 $i.Sha256
}

# ----------------------------------------------------------------------------------------------------------------
# Phase: GuestDisks - Windows from eval ISO (applied image's bcdboot), Linux from Ubuntu cloud image
# ----------------------------------------------------------------------------------------------------------------
function Invoke-PhaseGuestDisks {
    $data = Get-DataRoot
    $adminPw = Get-AdminPassword
    $winGuests = @($Manifest.Guests | Where-Object { $_.Os -eq 'Windows' })
    $linGuests = @($Manifest.Guests | Where-Object { $_.Os -eq 'Linux' })

    if ($winGuests.Count -gt 0) {
        $winBase = Join-Path $data 'base\windows-base.vhdx'
        if (-not $script:State.ContainsKey('WindowsBaseReady') -or -not $script:State['WindowsBaseReady'] -or -not (Test-Path $winBase)) {
            $info = New-LabWindowsBaseDisk -IsoPath (Get-MediaPath $Manifest.Media.WindowsServer2016.File) -VhdxPath $winBase -SizeGB 80
            $script:State['WindowsImage'] = "$($info.ImageName) $($info.Version)"
            $script:State['WindowsBaseReady'] = $true
            Save-State
        }
        foreach ($g in $winGuests) {
            $vhd = Get-GuestVhdPath $g.Name
            if (Test-Path $vhd) { continue }
            New-Item -ItemType Directory -Path (Split-Path $vhd -Parent) -Force | Out-Null
            $tmp = "$vhd.building.vhdx"
            Write-LabLog "Creating disk for $($g.Name) (full copy of the base disk)"
            Copy-Item -Path $winBase -Destination $tmp -Force
            Set-LabWindowsGuestOfflineConfig -VhdxPath $tmp -ComputerName $g.Name -AdminUsername $Config.AdminUsername -AdminPassword $adminPw
            Move-Item -Path $tmp -Destination $vhd -Force
            Write-LabLog "Disk ready: $vhd" -Level OK
        }
    }

    if ($linGuests.Count -gt 0) {
        $pub = Initialize-LabSshKey
        $linBase = Join-Path $data 'base\ubuntu-base.vhdx'
        if (-not (Test-Path $linBase)) {
            New-LabLinuxBaseDisk -CloudImagePath (Get-MediaPath $Manifest.Media.Ubuntu2204.File) -QemuImgZip (Get-MediaPath $Manifest.Media.QemuImg.File) -VhdxPath "$linBase.tmp.vhdx" -SizeGB 40
            Move-Item "$linBase.tmp.vhdx" $linBase -Force
        }
        foreach ($g in $linGuests) {
            $vhd = Get-GuestVhdPath $g.Name
            $dir = Split-Path $vhd -Parent
            New-Item -ItemType Directory -Path $dir -Force | Out-Null
            if (-not (Test-Path $vhd)) {
                Copy-Item -Path $linBase -Destination "$vhd.building.vhdx" -Force
                Move-Item "$vhd.building.vhdx" $vhd -Force
            }
            $seed = Join-Path $dir 'seed.iso'
            if (-not (Test-Path $seed)) {
                New-LabLinuxSeedIso -Guest $g -AdminUsername $Config.AdminUsername -PublicKey $pub -IsoPath $seed -Network $Manifest.Network -DomainSuffix $Manifest.DomainSuffix
            }
            Write-LabLog "Disk + cloud-init seed ready: $($g.Name)" -Level OK
        }
    }
}

# ----------------------------------------------------------------------------------------------------------------
# Phase: GuestVMs - Gen2, Secure Boot OFF (Catalyst Hyper-V migration doesn't support UEFI Secure Boot)
# ----------------------------------------------------------------------------------------------------------------
function Invoke-PhaseGuestVMs {
    $data = Get-DataRoot
    $i = 0
    foreach ($g in $Manifest.Guests) {
        $i++
        $vm = Get-VM -Name $g.Name -ErrorAction SilentlyContinue
        if (-not $vm) {
            Write-LabLog "Creating VM $($g.Name) ($($g.Cpu) vCPU, $($g.MemoryGB) GB)"
            $vm = New-VM -Name $g.Name -Generation 2 -MemoryStartupBytes ([int64]$g.MemoryGB * 1GB) -VHDPath (Get-GuestVhdPath $g.Name) -SwitchName $Manifest.Network.SwitchName -Path (Join-Path $data 'vms')
        }
        if ($vm.State -eq 'Off') {
            Set-VMProcessor -VMName $g.Name -Count $g.Cpu
            Set-VMMemory -VMName $g.Name -DynamicMemoryEnabled $false -StartupBytes ([int64]$g.MemoryGB * 1GB)
            Set-VMFirmware -VMName $g.Name -EnableSecureBoot Off
            Set-VM -Name $g.Name -AutomaticCheckpointsEnabled $false -CheckpointType Production -AutomaticStartAction Start -AutomaticStartDelay ($i * 20) -AutomaticStopAction ShutDown -Notes 'ModernHotel Catalyst Lab guest'
            Enable-VMIntegrationService -VMName $g.Name -Name 'Guest Service Interface'
            if ($g.Os -eq 'Linux' -and -not (Get-VMDvdDrive -VMName $g.Name)) {
                Add-VMDvdDrive -VMName $g.Name -Path (Join-Path (Split-Path (Get-GuestVhdPath $g.Name) -Parent) 'seed.iso')
            }
            Set-VMFirmware -VMName $g.Name -FirstBootDevice (Get-VMHardDiskDrive -VMName $g.Name | Select-Object -First 1)
            Start-VM -Name $g.Name
            Write-LabLog "Started $($g.Name) (Secure Boot off)" -Level OK
        }
        $fw = Get-VMFirmware -VMName $g.Name
        if ($fw.SecureBoot -ne 'Off') { throw "Secure Boot is still enabled on $($g.Name)." }
    }
}

# ----------------------------------------------------------------------------------------------------------------
# Phase: WaitGuests - wait for first boot and apply base configuration
# ----------------------------------------------------------------------------------------------------------------
function Invoke-PhaseWaitGuests {
    $errors = @()
    $n = $Manifest.Network
    foreach ($g in $Manifest.Guests) {
        $gs = Get-GuestState $g.Name
        if ($gs.ContainsKey('Ready') -and $gs['Ready']) { continue }
        try {
            if ((Get-VM -Name $g.Name).State -ne 'Running') { Start-VM -Name $g.Name }
            if ($g.Os -eq 'Windows') {
                $cred = Get-LabGuestCredential -ComputerName $g.Name
                Wait-LabWindowsGuest -VMName $g.Name -Credential $cred -TimeoutMinutes 45 | Out-Null
                Invoke-LabGuestScript -VMName $g.Name -Credential $cred -ScriptName 'Initialize-Guest.ps1' -Parameters @{
                    IPAddress    = $g.IP
                    PrefixLength = $n.PrefixLength
                    Gateway      = $n.Gateway
                    DnsServer    = $n.Gateway
                    DnsSuffix    = $Manifest.DomainSuffix
                } | Out-Null
            }
            else {
                Wait-LabLinuxGuest -IP $g.IP -User $Config.AdminUsername -TimeoutMinutes 30 | Out-Null
                $pw = Get-AdminPassword
                $script = "export LAB_ADMIN_USER='$($Config.AdminUsername)'`nexport LAB_ADMIN_PASSWORD_B64='$(ConvertTo-LabBase64 $pw)'`nexport LAB_DOMAIN='$($Manifest.DomainSuffix)'`n" +
                    (Get-Content (Join-Path $LabRoot 'scripts\init-linux-guest.sh') -Raw)
                Invoke-LabSsh -HostName $g.IP -User $Config.AdminUsername -Script $script | Out-Null
            }
            $gs['Ready'] = $true
            $gs['ReadyUtc'] = (Get-Date).ToUniversalTime().ToString('o')
            Save-State
            Write-LabLog "$($g.Name) ready at $($g.IP)" -Level OK
        }
        catch {
            $gs['LastError'] = $_.Exception.Message
            Save-State
            $errors += "$($g.Name): $($_.Exception.Message)"
            Write-LabLog "$($g.Name) not ready: $($_.Exception.Message)" -Level ERROR
        }
    }
    if ($errors.Count -gt 0) { throw ($errors -join ' | ') }
}

# ----------------------------------------------------------------------------------------------------------------
# Phase: Workloads - install the hotel apps from GitHub Release assets (order: sql, pg, files, svc, web, java)
# ----------------------------------------------------------------------------------------------------------------
function Invoke-WindowsWorkload {
    param([hashtable]$Guest, [string]$ScriptName, [hashtable]$Parameters, [string[]]$Files)
    $cred = Get-LabGuestCredential -ComputerName $Guest.Name
    for ($pass = 1; $pass -le 3; $pass++) {
        $result = Invoke-LabGuestScript -VMName $Guest.Name -Credential $cred -ScriptName $ScriptName -Parameters $Parameters -Files $Files
        if (@($result) -contains 'REBOOT_REQUIRED') {
            Restart-LabWindowsGuest -VMName $Guest.Name -Credential $cred
            $Files = @()   # already copied
            continue
        }
        return
    }
    throw "$ScriptName on $($Guest.Name) still requires a reboot after 3 passes."
}

function Invoke-PhaseWorkloads {
    $errors = @()
    $vault = $Config.KeyVaultName
    foreach ($g in $Manifest.Guests) {
        $gs = Get-GuestState $g.Name
        if ($gs.ContainsKey('Workload') -and $gs['Workload'] -eq 'Done') { continue }
        if (-not ($gs.ContainsKey('Ready') -and $gs['Ready'])) { $errors += "$($g.Name): guest not ready"; continue }
        Write-LabLog "Installing workload '$($g.Role)' on $($g.Name)"
        try {
            switch ($g.Role) {
                'Sql' {
                    $files = @((Get-SqlInstaller), (Get-RequiredFile -Asset 'hotel-db-sqlserver.sql'))
                    Invoke-WindowsWorkload -Guest $g -ScriptName 'Install-HotelSql.ps1' -Files $files -Parameters @{
                        InstallerPath   = 'C:\LabSetup\' + (Split-Path $files[0] -Leaf)
                        DatabaseScript  = 'C:\LabSetup\hotel-db-sqlserver.sql'
                        AppLogin        = 'hotel_app'
                        AppPassword     = (Get-LabSecret -VaultName $vault -Name 'hotel-sql-app-password')
                    }
                }
                'Web' {
                    $files = @((Get-RequiredFile -MediaKey 'DotNet48'), (Get-RequiredFile -Asset 'hotel-web-legacy.zip'))
                    Invoke-WindowsWorkload -Guest $g -ScriptName 'Install-HotelWeb.ps1' -Files $files -Parameters @{
                        PackagePath          = 'C:\LabSetup\hotel-web-legacy.zip'
                        DotNetInstallerPath  = 'C:\LabSetup\' + (Split-Path $files[0] -Leaf)
                        SqlAppPassword       = (Get-LabSecret -VaultName $vault -Name 'hotel-sql-app-password')
                        DataMode             = 'Sql'
                    }
                }
                'Svc' {
                    $files = @((Get-RequiredFile -MediaKey 'DotNet48'), (Get-RequiredFile -Asset 'hotel-svc-legacy.zip'))
                    Invoke-WindowsWorkload -Guest $g -ScriptName 'Install-HotelSvc.ps1' -Files $files -Parameters @{
                        PackagePath          = 'C:\LabSetup\hotel-svc-legacy.zip'
                        DotNetInstallerPath  = 'C:\LabSetup\' + (Split-Path $files[0] -Leaf)
                        SqlAppPassword       = (Get-LabSecret -VaultName $vault -Name 'hotel-sql-app-password')
                    }
                }
                'Files' {
                    Invoke-WindowsWorkload -Guest $g -ScriptName 'Install-HotelFiles.ps1' -Files @() -Parameters @{
                        AdminUsername = $Config.AdminUsername
                    }
                }
                'Postgres' {
                    $sql = Get-RequiredFile -Asset 'loyalty-db-postgres.sql'
                    Copy-LabScp -HostName $g.IP -User $Config.AdminUsername -Path $sql -RemotePath '/tmp/loyalty-db-postgres.sql'
                    $pw = Get-LabSecret -VaultName $vault -Name 'loyalty-pg-app-password'
                    $script = "export LOYALTY_DB_PASSWORD_B64='$(ConvertTo-LabBase64 $pw)'`nexport LAB_ADMIN_PASSWORD_B64='$(ConvertTo-LabBase64 (Get-AdminPassword))'`nexport LAB_SUBNET='$($Manifest.Network.Prefix)/$($Manifest.Network.PrefixLength)'`nexport LOYALTY_SQL='/tmp/loyalty-db-postgres.sql'`n" +
                        (Get-Content (Join-Path $LabRoot 'scripts\install-hotel-pg.sh') -Raw)
                    Invoke-LabSsh -HostName $g.IP -User $Config.AdminUsername -Script $script | Out-Null
                }
                'Java' {
                    $war = Get-RequiredFile -Asset 'loyalty.war'
                    Copy-LabScp -HostName $g.IP -User $Config.AdminUsername -Path $war -RemotePath '/tmp/loyalty.war'
                    $pw = Get-LabSecret -VaultName $vault -Name 'loyalty-pg-app-password'
                    $script = "export LOYALTY_DB_PASSWORD_B64='$(ConvertTo-LabBase64 $pw)'`nexport LOYALTY_DB_HOST='hotel-pg.$($Manifest.DomainSuffix)'`nexport LOYALTY_WAR='/tmp/loyalty.war'`n" +
                        (Get-Content (Join-Path $LabRoot 'scripts\install-hotel-java.sh') -Raw)
                    Invoke-LabSsh -HostName $g.IP -User $Config.AdminUsername -Script $script | Out-Null
                }
                default { throw "Unknown role $($g.Role)" }
            }
            $gs['Workload'] = 'Done'
            $gs.Remove('LastError')
            Save-State
            Write-LabLog "Workload '$($g.Role)' installed on $($g.Name)" -Level OK
        }
        catch {
            $gs['Workload'] = 'Failed'
            $gs['LastError'] = $_.Exception.Message
            Save-State
            $errors += "$($g.Name): $($_.Exception.Message)"
            Write-LabLog "Workload on $($g.Name) failed: $($_.Exception.Message)" -Level ERROR
        }
    }
    if ($errors.Count -gt 0) { throw ($errors -join ' | ') }
}

# ----------------------------------------------------------------------------------------------------------------
# Phase: SmokeTest
# ----------------------------------------------------------------------------------------------------------------
function Invoke-PhaseSmokeTest {
    $results = @(Test-LabSmoke -Tests $Manifest.SmokeTests)
    $script:State['SmokeTests'] = @($results | ForEach-Object { @{ Test = $_.Test; Passed = $_.Passed; Detail = $_.Detail } })
    Save-State
    foreach ($r in $results) {
        $lvl = 'OK'; if (-not $r.Passed) { $lvl = 'WARN' }
        Write-LabLog ("{0}: {1} ({2})" -f $r.Test, $(if ($r.Passed) { 'PASS' } else { 'FAIL' }), $r.Detail) -Level $lvl
    }
    $failed = @($results | Where-Object { -not $_.Passed })
    if ($failed.Count -gt 0) { throw "Smoke tests failed: $(($failed | ForEach-Object Test) -join ', ')" }
}

# ----------------------------------------------------------------------------------------------------------------
# Phase: Appliance - import the Azure Catalyst (Azure Migrate) Hyper-V appliance VM; registration stays manual
# ----------------------------------------------------------------------------------------------------------------
function Get-ApplianceMemoryGB {
    # Lite host sizes (64 GB) cannot fit the 32 GB appliance next to the guests: use Microsoft's 16 GB minimum.
    param([hashtable]$A)
    $hostGB = [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB)
    if ($A.LiteMemoryGB -and $A.LiteHostMemoryGB -and $hostGB -lt $A.LiteHostMemoryGB) {
        Write-LabLog "Host has $hostGB GB RAM (Lite profile): appliance gets $($A.LiteMemoryGB) GB instead of $($A.MemoryGB) GB." -Level WARN
        return [int]$A.LiteMemoryGB
    }
    return [int]$A.MemoryGB
}

function Set-ApplianceVmConfig {
    # Shared by the create path and the resume path (VM left half-configured by an interrupted run). VM must be Off.
    param([hashtable]$A)
    Set-VMProcessor -VMName $A.Name -Count $A.Cpu
    Set-VMMemory -VMName $A.Name -DynamicMemoryEnabled $false -StartupBytes ([int64](Get-ApplianceMemoryGB -A $A) * 1GB)
    Get-VMNetworkAdapter -VMName $A.Name | Select-Object -Skip 1 | Remove-VMNetworkAdapter
    if (-not (Get-VMNetworkAdapter -VMName $A.Name)) { Add-VMNetworkAdapter -VMName $A.Name -SwitchName $Manifest.Network.SwitchName }
    Get-VMNetworkAdapter -VMName $A.Name | Connect-VMNetworkAdapter -SwitchName $Manifest.Network.SwitchName
    Set-VMNetworkAdapter -VMName $A.Name -StaticMacAddress $A.MacAddress
    Set-VM -Name $A.Name -AutomaticCheckpointsEnabled $false -AutomaticStartAction Start -AutomaticStartDelay 180 -AutomaticStopAction ShutDown -Notes 'Azure Catalyst (Azure Migrate) appliance - register manually (docs/02-discover-appliance.md)'
    Enable-VMIntegrationService -VMName $A.Name -Name 'Guest Service Interface'
}

function Invoke-PhaseAppliance {
    $a = $Manifest.Appliance
    if (-not $a.Enabled) { Write-LabLog 'Appliance disabled in manifest.'; return }
    $existing = Get-VM -Name $a.Name -ErrorAction SilentlyContinue
    if ($existing) {
        if ($existing.State -eq 'Off') {
            Write-LabLog "$($a.Name) exists but is off; reconciling CPU/memory/NIC/MAC before starting."
            Set-ApplianceVmConfig -A $a
            Start-VM -Name $a.Name
        }
        elseif ($existing.State -ne 'Running') { Start-VM -Name $a.Name }
        Write-LabLog "$($a.Name) already exists ($((Get-VM -Name $a.Name).State))." -Level OK
        return
    }
    $zip = Get-RequiredFile -MediaKey 'Appliance'
    $extract = Join-Path (Get-DataRoot) 'appliance\extracted'
    if (-not (Get-ChildItem -Path $extract -Include '*.vhd', '*.vhdx' -Recurse -ErrorAction SilentlyContinue)) {
        New-Item -ItemType Directory -Path $extract -Force | Out-Null
        Write-LabLog 'Extracting appliance package (several GB, ~10 min)'
        & tar.exe -xf $zip -C $extract
        if ($LASTEXITCODE -ne 0) {
            Write-LabLog "tar.exe failed ($LASTEXITCODE); falling back to Expand-Archive" -Level WARN
            Expand-Archive -Path $zip -DestinationPath $extract -Force
        }
    }
    $vmDir = Join-Path (Get-DataRoot) "vms\$($a.Name)"
    New-Item -ItemType Directory -Path $vmDir -Force | Out-Null
    $vmcx = Get-ChildItem -Path $extract -Filter '*.vmcx' -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
    $vm = $null
    if ($vmcx) {
        try {
            $report = Compare-VM -Path $vmcx.FullName -Copy -GenerateNewId -VirtualMachinePath $vmDir -VhdDestinationPath (Join-Path $vmDir 'Virtual Hard Disks')
            foreach ($inc in $report.Incompatibilities) {
                if ($inc.Source -is [Microsoft.HyperV.PowerShell.VMNetworkAdapter]) { $inc.Source | Connect-VMNetworkAdapter -SwitchName $Manifest.Network.SwitchName }
            }
            $vm = Import-VM -CompatibilityReport $report
            Write-LabLog "Imported appliance VM from $($vmcx.FullName)"
        }
        catch { Write-LabLog "Import-VM failed ($($_.Exception.Message)); creating the VM from the disk instead." -Level WARN }
    }
    if (-not $vm) {
        $disk = Get-ChildItem -Path $extract -Include '*.vhd', '*.vhdx' -Recurse | Sort-Object Length -Descending | Select-Object -First 1
        if (-not $disk) { throw 'No VHD/VHDX found in the appliance package.' }
        $target = Join-Path $vmDir $disk.Name
        Copy-Item $disk.FullName $target -Force
        $gen = 1; if ($disk.Extension -eq '.vhdx') { $gen = 2 }
        $vm = New-VM -Name $a.Name -Generation $gen -MemoryStartupBytes ([int64](Get-ApplianceMemoryGB -A $a) * 1GB) -VHDPath $target -SwitchName $Manifest.Network.SwitchName -Path (Join-Path (Get-DataRoot) 'vms')
    }
    if ($vm.Name -ne $a.Name) { Rename-VM -VM $vm -NewName $a.Name }
    Set-ApplianceVmConfig -A $a
    Start-VM -Name $a.Name
    Write-LabLog "Appliance VM $($a.Name) started (DHCP reservation $($a.IP)). Complete its setup manually - see docs/02-discover-appliance.md." -Level OK
    # Free ~7.5 GB: the extracted copy is no longer needed once the VM has its own disk.
    Remove-Item $extract -Recurse -Force -ErrorAction SilentlyContinue
}

# ----------------------------------------------------------------------------------------------------------------
# Phase: Tools - pre-download installers for the manual steps, gh CLI, shortcuts
# ----------------------------------------------------------------------------------------------------------------
function Invoke-PhaseTools {
    $tools = Join-Path $LabRoot 'tools'
    New-Item -ItemType Directory -Path $tools, (Join-Path $LabRoot 'keys') -Force | Out-Null
    $warn = @()
    foreach ($t in $Manifest.Tools) {
        try { Invoke-LabDownload -Urls @($t.Url) -Destination (Join-Path $tools $t.File) -MinBytes 100000 | Out-Null }
        catch { $warn += $t.File; Write-LabLog "Tool download failed: $($t.File): $($_.Exception.Message)" -Level WARN }
    }
    try {
        if (-not (Get-Command gh.exe -ErrorAction SilentlyContinue) -and -not (Test-Path "$env:ProgramFiles\GitHub CLI\gh.exe")) {
            $rel = Invoke-RestMethod -Uri 'https://api.github.com/repos/cli/cli/releases/latest' -UseBasicParsing -Headers @{ 'User-Agent' = 'ModernHotelLab' }
            $asset = $rel.assets | Where-Object { $_.name -like '*windows_amd64.msi' } | Select-Object -First 1
            $msi = Invoke-LabDownload -Urls @($asset.browser_download_url) -Destination (Join-Path $tools $asset.name) -MinBytes 1000000
            $p = Start-Process msiexec.exe -ArgumentList "/i `"$msi`" /qn /norestart" -Wait -PassThru
            if ($p.ExitCode -ne 0 -and $p.ExitCode -ne 3010) { throw "gh MSI exit code $($p.ExitCode)" }
        }
    }
    catch { $warn += 'gh'; Write-LabLog "gh CLI install failed: $($_.Exception.Message)" -Level WARN }
    # Azure Storage Mover agent image (~1.8 GB) so wave 0 can create the agent VM without waiting for a download.
    try {
        $sma = Join-Path $LabRoot 'scripts\New-StorageMoverAgent.ps1'
        if (Test-Path $sma) { & $sma -DownloadOnly | ForEach-Object { Write-LabLog $_ } }
        else { Write-LabLog "Storage Mover agent script not found: $sma" -Level WARN }
    }
    catch { $warn += 'StorageMoverAgent'; Write-LabLog "Storage Mover agent image download failed: $($_.Exception.Message)" -Level WARN }

    @"
ModernHotel Catalyst Lab - tools (pre-downloaded by the bootstrap)

AzureSiteRecoveryProvider.exe      Hyper-V replication provider. Install with ..\scripts\Register-ReplicationProvider.ps1
                                   after downloading the vault key file from the Azure portal (docs/06-lift-and-shift.md).
AzureMigrateCollector.zip          Azure Catalyst Collector (offline discovery). ..\scripts\Install-Collector.ps1 (docs/03-discover-collector.md)
AzureMigrateInstaller-Script.zip   Appliance installer script (alternative to the pre-imported appliance VM).
AzureMigrateInstaller-Physical.zip Physical-server appliance installer script (docs/06b-agent-based-physical.md).
StorageMoverAgent-HyperV.vhdx.zip  Azure Storage Mover agent image (wave 0, HotelDocs -> Azure Files). Create the agent VM with
                                   ..\scripts\New-StorageMoverAgent.ps1 (or scripts/Deploy-WaveTargets.ps1 -Wave 0 from your PC).
GitHub CLI                         Installed system-wide (gh).

Lab status:  C:\Lab\LAB-STATUS.md      Logs: C:\Lab\logs      Key files: C:\Lab\keys
"@ | Set-Content -Path (Join-Path $tools 'README.txt') -Encoding UTF8

    $shell = New-Object -ComObject WScript.Shell
    $desk = [Environment]::GetFolderPath('CommonDesktopDirectory')
    $links = @(
        @{ Name = 'Lab status';         Target = "$env:SystemRoot\System32\notepad.exe"; Args = "$LabRoot\LAB-STATUS.md" }
        @{ Name = 'Lab status (live)';  Target = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"; Args = "-NoExit -ExecutionPolicy Bypass -File `"$LabRoot\scripts\Get-LabStatus.ps1`"" }
        @{ Name = 'Hyper-V Manager';    Target = "$env:SystemRoot\System32\virtmgmt.msc"; Args = '' }
        @{ Name = 'Lab tools';          Target = $tools; Args = '' }
        @{ Name = 'Lab scripts';        Target = "$LabRoot\scripts"; Args = '' }
    )
    foreach ($l in $links) {
        $s = $shell.CreateShortcut((Join-Path $desk "$($l.Name).lnk"))
        $s.TargetPath = $l.Target
        if ($l.Args) { $s.Arguments = $l.Args }
        $s.Save()
    }
    # Steady read-only traffic so Catalyst agentless dependency analysis sees web->svc->sql connections, not only java->pg.
    try {
        $traffic = Join-Path $LabRoot 'scripts\Start-HotelTraffic.ps1'
        if (Test-Path $traffic) { & $traffic -Install | ForEach-Object { Write-LabLog $_ -Level OK } }
        else { Write-LabLog "Traffic generator not found: $traffic" -Level WARN }
    }
    catch { $warn += 'traffic generator'; Write-LabLog "Traffic generator setup failed: $($_.Exception.Message)" -Level WARN }
    # Admins (not just SYSTEM) need to read status, logs and tools.
    icacls.exe $LabRoot /grant 'Administrators:(OI)(CI)F' | Out-Null
    if ($warn.Count -gt 0) { throw "Some tools could not be downloaded: $($warn -join ', ')" }
}

# ----------------------------------------------------------------------------------------------------------------
# Phase: Finalize
# ----------------------------------------------------------------------------------------------------------------
function Invoke-PhaseFinalize {
    # The full LAB-STATUS.md (with live checks) is written by the runner once all phases have been evaluated.
    Write-LabLog "Lab scripts: $LabRoot\scripts  |  Tools: $LabRoot\tools  |  Next: docs/02-discover-appliance.md" -Level OK
}

# ================================================================================================================
# Runner
# ================================================================================================================
try {
    if ($ResetPhase) {
        $idx = [array]::IndexOf(@($PhaseOrder | ForEach-Object { $_.Name }), $ResetPhase)
        foreach ($ph in ($PhaseOrder | Select-Object -Skip $idx)) { $State.Phases.Remove($ph.Name) }
        if ($ResetPhase -eq 'Workloads') {
            foreach ($k in @($State.Guests.Keys)) { if (-not $Guest -or $k -in $Guest) { $State.Guests[$k].Remove('Workload') } }
        }
        if ($ResetPhase -eq 'WaitGuests') { foreach ($k in @($State.Guests.Keys)) { $State.Guests[$k].Remove('Ready') } }
    }
    $State['Status'] = 'Running'
    $State['ReleaseRepo'] = $Config.AppReleaseRepo
    $State['ReleaseTag'] = $Config.AppReleaseTag
    Save-State

    foreach ($phase in $PhaseOrder) {
        $name = $phase.Name
        if (-not $State.Phases.ContainsKey($name)) { $State.Phases[$name] = @{ Status = 'Pending'; Attempts = 0 } }
        $ps = $State.Phases[$name]
        if ($ps['Status'] -in 'Done', 'Warning') { continue }

        Set-LabPhase -Name $name
        $State['CurrentPhase'] = $name
        $succeeded = $false
        for ($attempt = 1; $attempt -le 3; $attempt++) {
            $ps['Status'] = 'Running'
            $ps['Attempts'] = [int]$ps['Attempts'] + 1
            $ps['StartedUtc'] = (Get-Date).ToUniversalTime().ToString('o')
            Save-State
            Update-StatusFile
            Write-LabLog "=== Phase $name (attempt $attempt/3) ==="
            try {
                $result = & "Invoke-Phase$name"
                if (@($result) -contains 'Reboot') {
                    $ps['Status'] = 'RebootPending'
                    Save-State
                    Write-LabLog 'Rebooting host; the scheduled task resumes this phase at startup.'
                    Update-StatusFile
                    $mutex.ReleaseMutex()
                    Restart-Computer -Force
                    exit 0
                }
                $ps['Status'] = 'Done'
                $ps.Remove('Error')
                $ps['EndedUtc'] = (Get-Date).ToUniversalTime().ToString('o')
                Save-State
                Write-LabLog "Phase $name completed." -Level OK
                $succeeded = $true
                break
            }
            catch {
                $ps['Error'] = $_.Exception.Message
                Save-State
                Write-LabLog "Phase $name failed: $($_.Exception.Message)" -Level ERROR
                Write-LabLog ($_.ScriptStackTrace) -Level ERROR
                if ($attempt -lt 3) { Start-Sleep -Seconds (60 * $attempt) }
            }
        }
        if (-not $succeeded) {
            if ($phase.Critical) {
                $ps['Status'] = 'Failed'
                $State['Status'] = 'Failed'
                Save-State
                Update-StatusFile
                Write-LabLog "Critical phase $name failed. Fix the cause (see C:\Lab\logs\$name.log and docs/99-troubleshooting.md), then run: Start-ScheduledTask -TaskName $TaskName" -Level ERROR
                exit 1
            }
            $ps['Status'] = 'Warning'
            Save-State
            Write-LabLog "Phase $name finished with warnings; continuing. Re-run later with: .\Initialize-LabHost.ps1 -Mode Run -ResetPhase $name" -Level WARN
        }
    }

    $warnings = @($State.Phases.Keys | Where-Object { $State.Phases[$_]['Status'] -eq 'Warning' })
    if ($warnings.Count -gt 0) { $State['Status'] = 'CompletedWithWarnings' } else { $State['Status'] = 'Completed' }
    $State['CurrentPhase'] = ''
    $State['CompletedUtc'] = (Get-Date).ToUniversalTime().ToString('o')
    Save-State
    Set-LabPhase -Name 'Finalize'
    try { & (Join-Path $LabRoot 'scripts\Get-LabStatus.ps1') -OutputPath (Join-Path $LabRoot 'LAB-STATUS.md') | Out-Null }
    catch { Write-LabLog "Could not write final LAB-STATUS.md: $($_.Exception.Message)" -Level WARN }
    Write-LabLog "Lab bootstrap finished: $($State['Status'])" -Level OK
}
finally {
    try { $mutex.ReleaseMutex() } catch { }
    $mutex.Dispose()
}
