#Requires -Version 5.1
<#
.SYNOPSIS
  Shared helpers for the ModernHotel Catalyst Lab host bootstrap (Windows PowerShell 5.1).
.NOTES
  Secrets are never written to disk by this module: they are read from Key Vault through the VM's managed identity
  each time they are needed and passed in memory (PowerShell Direct parameters / SSH stdin).
#>
Set-StrictMode -Version 2.0

$script:LabRoot = 'C:\Lab'
$script:CurrentPhase = 'General'

# ----------------------------------------------------------------------------------------------------------------
# Logging, state and configuration
# ----------------------------------------------------------------------------------------------------------------
function Set-LabPhase {
    param([Parameter(Mandatory)][string]$Name)
    $script:CurrentPhase = $Name
}

function Write-LabLog {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, Position = 0)][AllowEmptyString()][string]$Message,
        [ValidateSet('INFO', 'WARN', 'ERROR', 'OK')][string]$Level = 'INFO'
    )
    $logDir = Join-Path $script:LabRoot 'logs'
    if (-not (Test-Path $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }
    $line = '{0} [{1}] [{2}] {3}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Level, $script:CurrentPhase, $Message
    Add-Content -Path (Join-Path $logDir 'bootstrap.log') -Value $line -Encoding UTF8
    Add-Content -Path (Join-Path $logDir ("{0}.log" -f $script:CurrentPhase)) -Value $line -Encoding UTF8
    Write-Host $line
}

function Get-LabManifest {
    $path = Join-Path $script:LabRoot 'scripts\LabManifest.psd1'
    if (-not (Test-Path $path)) { $path = Join-Path $PSScriptRoot 'LabManifest.psd1' }
    Import-PowerShellDataFile -Path $path
}

function Get-LabConfig {
    $path = Join-Path $script:LabRoot 'config.json'
    if (-not (Test-Path $path)) { throw "Lab config not found: $path (run Initialize-LabHost.ps1 -Mode Register first)" }
    Get-Content $path -Raw | ConvertFrom-Json
}

function ConvertTo-LabHashtable {
    param($InputObject)
    if ($null -eq $InputObject) { return $null }
    if ($InputObject -is [System.Management.Automation.PSCustomObject]) {
        $ht = @{}
        foreach ($p in $InputObject.PSObject.Properties) { $ht[$p.Name] = ConvertTo-LabHashtable $p.Value }
        return $ht
    }
    if ($InputObject -is [System.Collections.IEnumerable] -and $InputObject -isnot [string]) {
        return , @(foreach ($i in $InputObject) { ConvertTo-LabHashtable $i })
    }
    return $InputObject
}

function Get-LabState {
    $path = Join-Path $script:LabRoot 'state.json'
    if (Test-Path $path) {
        $ht = ConvertTo-LabHashtable (Get-Content $path -Raw | ConvertFrom-Json)
        if (-not $ht.ContainsKey('Phases')) { $ht['Phases'] = @{} }
        if (-not $ht.ContainsKey('Guests')) { $ht['Guests'] = @{} }
        return $ht
    }
    return @{ Status = 'NotStarted'; Phases = @{}; Guests = @{} }
}

function Save-LabState {
    param([Parameter(Mandatory)][hashtable]$State)
    $State['UpdatedUtc'] = (Get-Date).ToUniversalTime().ToString('o')
    $path = Join-Path $script:LabRoot 'state.json'
    $tmp = "$path.tmp"
    $State | ConvertTo-Json -Depth 6 | Set-Content -Path $tmp -Encoding UTF8
    Move-Item -Path $tmp -Destination $path -Force
}

function Get-LabDataRoot {
    $state = Get-LabState
    if ($state.ContainsKey('DataRoot') -and $state['DataRoot']) { return [string]$state['DataRoot'] }
    throw 'DataRoot not set yet (Disk phase has not completed).'
}

function Invoke-LabRetry {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][scriptblock]$ScriptBlock,
        [string]$Description = 'operation',
        [int]$Attempts = 5,
        [int]$DelaySeconds = 15
    )
    for ($i = 1; $i -le $Attempts; $i++) {
        try {
            return & $ScriptBlock
        }
        catch {
            if ($i -eq $Attempts) { throw }
            Write-LabLog "$Description failed (attempt $i/$Attempts): $($_.Exception.Message). Retrying in $DelaySeconds s." -Level WARN
            Start-Sleep -Seconds $DelaySeconds
            $DelaySeconds = [Math]::Min($DelaySeconds * 2, 300)
        }
    }
}

# ----------------------------------------------------------------------------------------------------------------
# Key Vault via managed identity (IMDS) - no Az modules required
# ----------------------------------------------------------------------------------------------------------------
function Get-LabAccessToken {
    param([string]$Resource = 'https://vault.azure.net')
    $uri = 'http://169.254.169.254/metadata/identity/oauth2/token?api-version=2018-02-01&resource=' + [uri]::EscapeDataString($Resource)
    $resp = Invoke-LabRetry -Description 'IMDS token' -Attempts 10 -DelaySeconds 10 -ScriptBlock {
        Invoke-RestMethod -Uri $uri -Headers @{ Metadata = 'true' } -Method Get -UseBasicParsing
    }
    return $resp.access_token
}

function Invoke-LabKeyVaultRequest {
    # Returns @{ Code = <http status>; Body = <object> }; retries throttling / RBAC propagation (403) / transient errors.
    param([string]$Uri, [string]$Method = 'Get', [string]$Body)
    $delay = 15
    for ($i = 1; $i -le 15; $i++) {
        $token = Get-LabAccessToken
        try {
            $p = @{ Uri = $Uri; Method = $Method; Headers = @{ Authorization = "Bearer $token" }; UseBasicParsing = $true }
            if ($Body) { $p['Body'] = $Body; $p['ContentType'] = 'application/json' }
            return @{ Code = 200; Body = (Invoke-RestMethod @p) }
        }
        catch {
            $code = 0
            if ($_.Exception.Response) { $code = [int]$_.Exception.Response.StatusCode }
            if ($code -eq 404) { return @{ Code = 404; Body = $null } }
            Write-LabLog "Key Vault $Method $($Uri.Split('?')[0]) failed (HTTP $code, attempt $i/15): $($_.Exception.Message)" -Level WARN
            Start-Sleep -Seconds $delay
            $delay = [Math]::Min($delay * 2, 120)
        }
    }
    throw "Key Vault request failed after retries: $($Uri.Split('?')[0]). Check the host identity has 'Key Vault Secrets Officer' on the vault."
}

function Get-LabSecret {
    param(
        [Parameter(Mandatory)][string]$VaultName,
        [Parameter(Mandatory)][string]$Name,
        [switch]$AllowMissing
    )
    $r = Invoke-LabKeyVaultRequest -Uri "https://$VaultName.vault.azure.net/secrets/$Name`?api-version=7.4"
    if ($r.Code -eq 404) {
        if ($AllowMissing) { return $null }
        throw "Key Vault secret '$Name' not found in $VaultName."
    }
    return [string]$r.Body.value
}

function Set-LabSecret {
    param(
        [Parameter(Mandatory)][string]$VaultName,
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][string]$Value
    )
    $body = @{ value = $Value; contentType = 'generated-by-lab-bootstrap' } | ConvertTo-Json
    $r = Invoke-LabKeyVaultRequest -Uri "https://$VaultName.vault.azure.net/secrets/$Name`?api-version=7.4" -Method Put -Body $body
    if ($r.Code -ne 200) { throw "Failed to write Key Vault secret '$Name' (HTTP $($r.Code))." }
}

function New-LabPassword {
    param([int]$Length = 24)
    # Alphanumeric only (safe in connection strings, T-SQL, shell and properties files) with all three classes.
    $upper = 'ABCDEFGHJKLMNPQRSTUVWXYZ'.ToCharArray()
    $lower = 'abcdefghijkmnopqrstuvwxyz'.ToCharArray()
    $digit = '23456789'.ToCharArray()
    $all = $upper + $lower + $digit
    $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    $bytes = New-Object byte[] ($Length)
    $rng.GetBytes($bytes)
    $chars = for ($i = 0; $i -lt $Length; $i++) { $all[$bytes[$i] % $all.Length] }
    $chars[0] = $upper[$bytes[0] % $upper.Length]
    $chars[1] = $lower[$bytes[1] % $lower.Length]
    $chars[2] = $digit[$bytes[2] % $digit.Length]
    $rng.Dispose()
    return (-join $chars)
}

function Get-OrCreateLabSecret {
    param([Parameter(Mandatory)][string]$VaultName, [Parameter(Mandatory)][string]$Name)
    $existing = Get-LabSecret -VaultName $VaultName -Name $Name -AllowMissing
    if ($existing) { return $existing }
    $value = New-LabPassword
    Set-LabSecret -VaultName $VaultName -Name $Name -Value $value
    Write-LabLog "Generated and stored Key Vault secret '$Name'."
    return $value
}

function Get-LabGuestCredential {
    param([Parameter(Mandatory)][string]$ComputerName)
    $cfg = Get-LabConfig
    $pw = Get-LabSecret -VaultName $cfg.KeyVaultName -Name 'lab-admin-password'
    $secure = ConvertTo-SecureString -String $pw -AsPlainText -Force
    New-Object System.Management.Automation.PSCredential("$ComputerName\$($cfg.AdminUsername)", $secure)
}

# ----------------------------------------------------------------------------------------------------------------
# Downloads
# ----------------------------------------------------------------------------------------------------------------
function Get-LabCurl {
    $curl = Join-Path $env:SystemRoot 'System32\curl.exe'
    if (Test-Path $curl) { return $curl }
    return $null
}

function Invoke-LabDownload {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string[]]$Urls,
        [Parameter(Mandatory)][string]$Destination,
        [long]$MinBytes = 1,
        [string]$Sha256 = ''
    )
    if ((Test-Path $Destination) -and ((Get-Item $Destination).Length -ge $MinBytes)) {
        Write-LabLog "Already downloaded: $Destination"
        return $Destination
    }
    $dir = Split-Path $Destination -Parent
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $partial = "$Destination.partial"
    $curl = Get-LabCurl
    foreach ($url in $Urls) {
        # A partial file from a different (fallback) URL must not be resumed.
        if (Test-Path $partial) { Remove-Item $partial -Force }
        for ($attempt = 1; $attempt -le 4; $attempt++) {
            try {
                Write-LabLog "Downloading $url -> $Destination (attempt $attempt)"
                if ($curl) {
                    & $curl -L --fail --silent --show-error --retry 5 --retry-delay 15 --connect-timeout 60 -C - -o $partial $url
                    if ($LASTEXITCODE -ne 0) { throw "curl exit code $LASTEXITCODE" }
                }
                else {
                    $ProgressPreference = 'SilentlyContinue'
                    Invoke-WebRequest -Uri $url -OutFile $partial -UseBasicParsing
                }
                $len = (Get-Item $partial).Length
                if ($len -lt $MinBytes) { Remove-Item $partial -Force; throw "Downloaded file too small ($len bytes < $MinBytes)" }
                if ($Sha256) {
                    $hash = (Get-FileHash -Path $partial -Algorithm SHA256).Hash
                    if ($hash -ne $Sha256.ToUpperInvariant()) { Remove-Item $partial -Force; throw "SHA256 mismatch ($hash)" }
                }
                Move-Item -Path $partial -Destination $Destination -Force
                Write-LabLog ("Downloaded {0} ({1:N0} MB)" -f (Split-Path $Destination -Leaf), ($len / 1MB)) -Level OK
                return $Destination
            }
            catch {
                Write-LabLog "Download failed from $url : $($_.Exception.Message)" -Level WARN
                Start-Sleep -Seconds (20 * $attempt)
            }
        }
    }
    throw "All download URLs failed for $Destination"
}

function Start-LabParallelDownload {
    <#
      Downloads several items concurrently with background jobs. Items: @{ Urls; Destination; MinBytes; Sha256 }.
      Returns a hashtable Destination -> $true/$false.
    #>
    param([Parameter(Mandatory)][object[]]$Items)
    $modulePath = Join-Path $script:LabRoot 'scripts\LabCommon.psm1'
    $pairs = foreach ($item in $Items) {
        $job = Start-Job -ArgumentList $modulePath, $item.Urls, $item.Destination, $item.MinBytes, $item.Sha256, $script:CurrentPhase -ScriptBlock {
            param($mod, $urls, $dest, $min, $sha, $phase)
            Import-Module $mod -Force
            Set-LabPhase -Name $phase
            Invoke-LabDownload -Urls $urls -Destination $dest -MinBytes $min -Sha256 $sha | Out-Null
            $dest
        }
        [pscustomobject]@{ Job = $job; Destination = $item.Destination }
    }
    $null = @($pairs | ForEach-Object { $_.Job }) | Wait-Job
    $results = @{}
    foreach ($pair in $pairs) {
        $j = $pair.Job
        $dest = $pair.Destination
        if ($j.State -eq 'Completed' -and (Test-Path $dest)) { $results[$dest] = $true }
        else {
            $err = ($j.ChildJobs | ForEach-Object { if ($_.JobStateInfo.Reason) { $_.JobStateInfo.Reason.Message } }) -join '; '
            Write-LabLog "Parallel download failed for $dest : $err" -Level ERROR
            $results[$dest] = $false
        }
        Receive-Job $j -ErrorAction SilentlyContinue | Out-Null
        Remove-Job $j -Force
    }
    return $results
}

function Get-LabReleaseAssetUrl {
    param([Parameter(Mandatory)][string]$Asset)
    $cfg = Get-LabConfig
    "https://github.com/$($cfg.AppReleaseRepo)/releases/download/$($cfg.AppReleaseTag)/$Asset"
}

# ----------------------------------------------------------------------------------------------------------------
# ISO creation (IMAPI2) - used for the cloud-init NoCloud seed (volume label "cidata")
# ----------------------------------------------------------------------------------------------------------------
function New-LabIsoFile {
    param(
        [Parameter(Mandatory)][string]$SourceFolder,
        [Parameter(Mandatory)][string]$Path,
        [string]$VolumeName = 'cidata'
    )
    if (-not ('LabIsoWriter' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.IO;
using System.Runtime.InteropServices.ComTypes;
public static class LabIsoWriter {
    public static void Write(object stream, string path) {
        IStream s = (IStream)stream;
        byte[] buffer = new byte[65536];
        IntPtr readPtr = System.Runtime.InteropServices.Marshal.AllocHGlobal(sizeof(int));
        try {
            using (FileStream fs = File.Create(path)) {
                while (true) {
                    s.Read(buffer, buffer.Length, readPtr);
                    int read = System.Runtime.InteropServices.Marshal.ReadInt32(readPtr);
                    if (read <= 0) break;
                    fs.Write(buffer, 0, read);
                }
            }
        } finally {
            System.Runtime.InteropServices.Marshal.FreeHGlobal(readPtr);
        }
    }
}
'@
    }
    $fsi = New-Object -ComObject IMAPI2FS.MsftFileSystemImage
    $fsi.FileSystemsToCreate = 3   # ISO9660 + Joliet
    $fsi.VolumeName = $VolumeName
    $fsi.Root.AddTree($SourceFolder, $false)
    $result = $fsi.CreateResultImage()
    if (Test-Path $Path) { Remove-Item $Path -Force }
    [LabIsoWriter]::Write($result.ImageStream, $Path)
    [System.Runtime.InteropServices.Marshal]::ReleaseComObject($fsi) | Out-Null
}

# ----------------------------------------------------------------------------------------------------------------
# Disk images
# ----------------------------------------------------------------------------------------------------------------
function Get-LabFreeDriveLetter {
    $used = (Get-PSDrive -PSProvider FileSystem).Name + (Get-Volume | Where-Object DriveLetter | ForEach-Object { [string]$_.DriveLetter })
    foreach ($l in [char[]]'WVUTSRQPONMLKJIHG') { if ($used -notcontains [string]$l) { return [string]$l } }
    throw 'No free drive letter.'
}

function Select-LabWindowsImageIndex {
    param([Parameter(Mandatory)][string]$WimPath)
    $images = Get-WindowsImage -ImagePath $WimPath
    $detailed = foreach ($img in $images) { Get-WindowsImage -ImagePath $WimPath -Index $img.ImageIndex }
    # Datacenter with Desktop Experience (InstallationType 'Server'), else Standard Desktop, else first.
    $pick = $detailed | Where-Object { $_.InstallationType -eq 'Server' -and $_.ImageName -match 'Datacenter' } | Select-Object -First 1
    if (-not $pick) { $pick = $detailed | Where-Object { $_.InstallationType -eq 'Server' } | Select-Object -First 1 }
    if (-not $pick) { $pick = $detailed | Select-Object -First 1 }
    Write-LabLog "Selected image index $($pick.ImageIndex): $($pick.ImageName) ($($pick.InstallationType)) version $($pick.Version)"
    return $pick
}

function New-LabWindowsBaseDisk {
    <#
      Builds a bootable Gen2 (UEFI/GPT) VHDX from an evaluation ISO.
      IMPORTANT: boot files are written with the APPLIED image's own bcdboot.exe (W:\Windows\System32\bcdboot.exe);
      the host's bcdboot fails against down-level images (c000003a) - root cause of the previous lab's unbootable guests.
    #>
    param(
        [Parameter(Mandatory)][string]$IsoPath,
        [Parameter(Mandatory)][string]$VhdxPath,
        [int]$SizeGB = 80
    )
    $mount = $null; $disk = $null
    try {
        $mount = Mount-DiskImage -ImagePath $IsoPath -PassThru
        Start-Sleep -Seconds 3
        $isoLetter = ($mount | Get-Volume).DriveLetter
        $wim = "${isoLetter}:\sources\install.wim"
        if (-not (Test-Path $wim)) { $wim = "${isoLetter}:\sources\install.esd" }
        if (-not (Test-Path $wim)) { throw "No install.wim/esd on $IsoPath" }
        $image = Select-LabWindowsImageIndex -WimPath $wim

        if (Test-Path $VhdxPath) { Remove-Item $VhdxPath -Force }
        New-VHD -Path $VhdxPath -SizeBytes ($SizeGB * 1GB) -Dynamic | Out-Null
        $disk = Mount-VHD -Path $VhdxPath -Passthru | Get-Disk
        Initialize-Disk -Number $disk.Number -PartitionStyle GPT
        $msrType = '{e3c9e316-0b5c-4db8-817d-f92df00215ae}'

        $sysLetter = Get-LabFreeDriveLetter
        $efi = New-Partition -DiskNumber $disk.Number -Size 260MB -GptType '{c12a7328-f81f-11d2-ba4b-00a0c93ec93b}'
        Format-Volume -Partition $efi -FileSystem FAT32 -NewFileSystemLabel 'System' -Confirm:$false | Out-Null
        $efi | Set-Partition -NewDriveLetter $sysLetter
        # Initialize-Disk may already have created an MSR; only add one if missing.
        if (-not (Get-Partition -DiskNumber $disk.Number | Where-Object { $_.GptType -eq $msrType })) {
            New-Partition -DiskNumber $disk.Number -Size 16MB -GptType $msrType | Out-Null
        }
        $winLetter = Get-LabFreeDriveLetter
        $win = New-Partition -DiskNumber $disk.Number -UseMaximumSize -GptType '{ebd0a0a2-b9e5-4433-87c0-68b6b72699c7}'
        Format-Volume -Partition $win -FileSystem NTFS -NewFileSystemLabel 'Windows' -Confirm:$false | Out-Null
        $win | Set-Partition -NewDriveLetter $winLetter

        Write-LabLog "Applying image index $($image.ImageIndex) to ${winLetter}: (this takes several minutes)"
        Expand-WindowsImage -ImagePath $wim -Index $image.ImageIndex -ApplyPath "${winLetter}:\" -ErrorAction Stop | Out-Null

        $bcdboot = "${winLetter}:\Windows\System32\bcdboot.exe"
        if (-not (Test-Path $bcdboot)) { throw "bcdboot.exe not found in applied image ($bcdboot)" }
        Write-LabLog "Running applied image's bcdboot: $bcdboot ${winLetter}:\Windows /s ${sysLetter}: /f UEFI"
        $out = & $bcdboot "${winLetter}:\Windows" /s "${sysLetter}:" /f UEFI 2>&1
        Write-LabLog ("bcdboot: " + ($out -join ' '))
        if ($LASTEXITCODE -ne 0) { throw "bcdboot failed with exit code $LASTEXITCODE" }
        if (-not (Test-Path "${sysLetter}:\EFI\Microsoft\Boot\BCD")) { throw 'BCD store missing after bcdboot.' }
        Write-LabLog "Base disk ready: $VhdxPath" -Level OK
        return @{ ImageName = $image.ImageName; Version = [string]$image.Version }
    }
    finally {
        if ($disk) { Dismount-VHD -Path $VhdxPath -ErrorAction SilentlyContinue }
        if ($mount) { Dismount-DiskImage -ImagePath $IsoPath -ErrorAction SilentlyContinue | Out-Null }
    }
}

function Get-LabUnattendXml {
    param(
        [Parameter(Mandatory)][string]$ComputerName,
        [Parameter(Mandatory)][string]$AdminUsername,
        [Parameter(Mandatory)][string]$AdminPassword
    )
    # Passwords are base64 (UTF-16LE of password + element name) as Windows Setup expects with PlainText=false.
    # Setup scrubs them from the cached copy; Initialize-Guest.ps1 + SetupComplete.cmd delete the file as well.
    $adm = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($AdminPassword + 'AdministratorPassword'))
    $usr = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($AdminPassword + 'Password'))
    $arch = 'processorArchitecture="amd64" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS" xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State"'
    return @"
<?xml version="1.0" encoding="utf-8"?>
<unattend xmlns="urn:schemas-microsoft-com:unattend">
  <settings pass="specialize">
    <component name="Microsoft-Windows-Shell-Setup" $arch>
      <ComputerName>$ComputerName</ComputerName>
      <TimeZone>UTC</TimeZone>
    </component>
    <component name="Microsoft-Windows-TerminalServices-LocalSessionManager" $arch>
      <fDenyTSConnections>false</fDenyTSConnections>
    </component>
    <component name="Networking-MPSSVC-Svc" $arch>
      <FirewallGroups>
        <FirewallGroup wcm:action="add" wcm:keyValue="RemoteDesktop">
          <Active>true</Active>
          <Group>@FirewallAPI.dll,-28752</Group>
          <Profile>all</Profile>
        </FirewallGroup>
      </FirewallGroups>
    </component>
    <component name="Microsoft-Windows-TCPIP" $arch>
      <Interfaces />
    </component>
  </settings>
  <settings pass="oobeSystem">
    <component name="Microsoft-Windows-International-Core" $arch>
      <InputLocale>en-US</InputLocale>
      <SystemLocale>en-US</SystemLocale>
      <UILanguage>en-US</UILanguage>
      <UserLocale>en-US</UserLocale>
    </component>
    <component name="Microsoft-Windows-Shell-Setup" $arch>
      <OOBE>
        <HideEULAPage>true</HideEULAPage>
        <HideLocalAccountScreen>true</HideLocalAccountScreen>
        <HideOnlineAccountScreens>true</HideOnlineAccountScreens>
        <HideWirelessSetupInOOBE>true</HideWirelessSetupInOOBE>
        <NetworkLocation>Work</NetworkLocation>
        <ProtectYourPC>3</ProtectYourPC>
        <SkipMachineOOBE>true</SkipMachineOOBE>
        <SkipUserOOBE>true</SkipUserOOBE>
      </OOBE>
      <UserAccounts>
        <AdministratorPassword>
          <Value>$adm</Value>
          <PlainText>false</PlainText>
        </AdministratorPassword>
        <LocalAccounts>
          <LocalAccount wcm:action="add">
            <Name>$AdminUsername</Name>
            <Group>Administrators</Group>
            <DisplayName>Lab Admin</DisplayName>
            <Password>
              <Value>$usr</Value>
              <PlainText>false</PlainText>
            </Password>
          </LocalAccount>
        </LocalAccounts>
      </UserAccounts>
      <TimeZone>UTC</TimeZone>
    </component>
  </settings>
</unattend>
"@
}

function Set-LabWindowsGuestOfflineConfig {
    param(
        [Parameter(Mandatory)][string]$VhdxPath,
        [Parameter(Mandatory)][string]$ComputerName,
        [Parameter(Mandatory)][string]$AdminUsername,
        [Parameter(Mandatory)][string]$AdminPassword
    )
    $disk = Mount-VHD -Path $VhdxPath -Passthru | Get-Disk
    try {
        $win = Get-Partition -DiskNumber $disk.Number | Where-Object { $_.GptType -eq '{ebd0a0a2-b9e5-4433-87c0-68b6b72699c7}' } | Select-Object -First 1
        if (-not $win.DriveLetter -or $win.DriveLetter -eq [char]0) { $win | Set-Partition -NewDriveLetter (Get-LabFreeDriveLetter); $win = Get-Partition -DiskNumber $disk.Number -PartitionNumber $win.PartitionNumber }
        $root = "$($win.DriveLetter):\"
        $panther = Join-Path $root 'Windows\Panther'
        New-Item -ItemType Directory -Path $panther -Force | Out-Null
        Get-LabUnattendXml -ComputerName $ComputerName -AdminUsername $AdminUsername -AdminPassword $AdminPassword |
            Set-Content -Path (Join-Path $panther 'unattend.xml') -Encoding UTF8
        $setupScripts = Join-Path $root 'Windows\Setup\Scripts'
        New-Item -ItemType Directory -Path $setupScripts -Force | Out-Null
        @(
            '@echo off'
            'del /f /q "%WINDIR%\Panther\unattend.xml" >nul 2>&1'
            'del /f /q "%WINDIR%\Panther\Unattend\unattend.xml" >nul 2>&1'
            'powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Enable-PSRemoting -Force -SkipNetworkProfileCheck"'
        ) | Set-Content -Path (Join-Path $setupScripts 'SetupComplete.cmd') -Encoding ASCII
        # SAN policy OnlineAll so data disks come online after migration.
        reg.exe load HKLM\LabGuestSystem "$root\Windows\System32\config\SYSTEM" | Out-Null
        try {
            reg.exe add 'HKLM\LabGuestSystem\ControlSet001\Services\partmgr\Parameters' /v SanPolicy /t REG_DWORD /d 1 /f | Out-Null
        }
        finally {
            [gc]::Collect(); Start-Sleep -Seconds 2
            reg.exe unload HKLM\LabGuestSystem | Out-Null
        }
    }
    finally {
        Dismount-VHD -Path $VhdxPath -ErrorAction SilentlyContinue
    }
}

function New-LabLinuxBaseDisk {
    param(
        [Parameter(Mandatory)][string]$CloudImagePath,
        [Parameter(Mandatory)][string]$QemuImgZip,
        [Parameter(Mandatory)][string]$VhdxPath,
        [int]$SizeGB = 40
    )
    $toolDir = Join-Path (Split-Path $QemuImgZip -Parent) 'qemu-img'
    if (-not (Test-Path (Join-Path $toolDir 'qemu-img.exe'))) { Expand-Archive -Path $QemuImgZip -DestinationPath $toolDir -Force }
    $qemu = Get-ChildItem -Path $toolDir -Filter 'qemu-img.exe' -Recurse | Select-Object -First 1
    if (-not $qemu) { throw 'qemu-img.exe not found after extraction.' }
    $work = "$CloudImagePath.work.qcow2"
    Copy-Item $CloudImagePath $work -Force
    & $qemu.FullName resize $work "${SizeGB}G" 2>&1 | ForEach-Object { Write-LabLog "qemu-img: $_" }
    if ($LASTEXITCODE -ne 0) { throw "qemu-img resize failed ($LASTEXITCODE)" }
    if (Test-Path $VhdxPath) { Remove-Item $VhdxPath -Force }
    & $qemu.FullName convert -f qcow2 -O vhdx -o subformat=dynamic $work $VhdxPath 2>&1 | ForEach-Object { Write-LabLog "qemu-img: $_" }
    if ($LASTEXITCODE -ne 0) { throw "qemu-img convert failed ($LASTEXITCODE)" }
    Remove-Item $work -Force
    # Hyper-V must be able to open the converted disk.
    $null = Get-VHD -Path $VhdxPath
    Write-LabLog "Linux base disk ready: $VhdxPath" -Level OK
}

function New-LabLinuxSeedIso {
    param(
        [Parameter(Mandatory)][hashtable]$Guest,
        [Parameter(Mandatory)][string]$AdminUsername,
        [Parameter(Mandatory)][string]$PublicKey,
        [Parameter(Mandatory)][string]$IsoPath,
        [Parameter(Mandatory)][hashtable]$Network,
        [Parameter(Mandatory)][string]$DomainSuffix
    )
    $tmp = Join-Path $env:TEMP ("seed-" + $Guest.Name)
    if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force }
    New-Item -ItemType Directory -Path $tmp | Out-Null
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    $metaData = "instance-id: $($Guest.Name)-v1`nlocal-hostname: $($Guest.Name)`n"
    # No password in the seed: the host authenticates with an SSH key and sets the password over SSH (stdin).
    $userData = @"
#cloud-config
hostname: $($Guest.Name)
fqdn: $($Guest.Name).$DomainSuffix
manage_etc_hosts: true
ssh_pwauth: true
users:
  - name: $AdminUsername
    groups: [sudo]
    shell: /bin/bash
    sudo: "ALL=(ALL) NOPASSWD:ALL"
    lock_passwd: false
    ssh_authorized_keys:
      - $PublicKey
package_update: true
packages:
  - linux-cloud-tools-virtual
  - linux-tools-virtual
  - curl
runcmd:
  - [ systemctl, enable, --now, ssh ]
"@
    $networkConfig = @"
version: 2
ethernets:
  lan:
    match:
      driver: hv_netvsc
    set-name: eth0
    dhcp4: false
    addresses: [$($Guest.IP)/$($Network.PrefixLength)]
    routes:
      - to: default
        via: $($Network.Gateway)
    nameservers:
      addresses: [$($Network.Gateway)]
      search: [$DomainSuffix]
"@
    [IO.File]::WriteAllText((Join-Path $tmp 'meta-data'), $metaData, $utf8)
    [IO.File]::WriteAllText((Join-Path $tmp 'user-data'), ($userData -replace "`r`n", "`n"), $utf8)
    [IO.File]::WriteAllText((Join-Path $tmp 'network-config'), ($networkConfig -replace "`r`n", "`n"), $utf8)
    New-LabIsoFile -SourceFolder $tmp -Path $IsoPath -VolumeName 'cidata'
    Remove-Item $tmp -Recurse -Force
}

# ----------------------------------------------------------------------------------------------------------------
# Guest access: PowerShell Direct (Windows) and SSH (Linux)
# ----------------------------------------------------------------------------------------------------------------
function Wait-LabWindowsGuest {
    param(
        [Parameter(Mandatory)][string]$VMName,
        [Parameter(Mandatory)][pscredential]$Credential,
        [int]$TimeoutMinutes = 40
    )
    $deadline = (Get-Date).AddMinutes($TimeoutMinutes)
    while ((Get-Date) -lt $deadline) {
        $hb = Get-VMIntegrationService -VMName $VMName -Name 'Heartbeat' -ErrorAction SilentlyContinue
        if ($hb -and $hb.PrimaryStatusDescription -eq 'OK') {
            try {
                $r = Invoke-Command -VMName $VMName -Credential $Credential -ScriptBlock { $env:COMPUTERNAME } -ErrorAction Stop
                Write-LabLog "$VMName reachable via PowerShell Direct (computer name $r)." -Level OK
                return $true
            }
            catch { Write-LabLog "$VMName heartbeat OK, PowerShell Direct not ready yet: $($_.Exception.Message)" }
        }
        Start-Sleep -Seconds 30
    }
    throw "$VMName did not become reachable via PowerShell Direct within $TimeoutMinutes minutes. Check the VM console in Hyper-V Manager."
}

function Invoke-LabGuestScript {
    <# Copies a guest script (and optional files) via PowerShell Direct and runs it with splatted parameters. #>
    param(
        [Parameter(Mandatory)][string]$VMName,
        [Parameter(Mandatory)][pscredential]$Credential,
        [Parameter(Mandatory)][string]$ScriptName,
        [hashtable]$Parameters = @{},
        [string[]]$Files = @()
    )
    $scriptPath = Join-Path $script:LabRoot "scripts\$ScriptName"
    $session = New-PSSession -VMName $VMName -Credential $Credential -ErrorAction Stop
    try {
        Invoke-Command -Session $session -ScriptBlock { New-Item -ItemType Directory -Path 'C:\LabSetup' -Force | Out-Null }
        Copy-Item -ToSession $session -Path $scriptPath -Destination "C:\LabSetup\$ScriptName" -Force
        foreach ($f in $Files) {
            Write-LabLog "Copying $(Split-Path $f -Leaf) to $VMName"
            Copy-Item -ToSession $session -Path $f -Destination ("C:\LabSetup\" + (Split-Path $f -Leaf)) -Force
        }
        $result = Invoke-Command -Session $session -ArgumentList $ScriptName, $Parameters -ScriptBlock {
            param($name, $p)
            $ErrorActionPreference = 'Stop'
            & "C:\LabSetup\$name" @p
        }
        foreach ($line in @($result)) { if ($line -is [string]) { Write-LabLog "[$VMName] $line" } }
        return $result
    }
    finally {
        Remove-PSSession $session -ErrorAction SilentlyContinue
    }
}

function Restart-LabWindowsGuest {
    param([Parameter(Mandatory)][string]$VMName, [Parameter(Mandatory)][pscredential]$Credential)
    Write-LabLog "Restarting $VMName"
    Restart-VM -Name $VMName -Force -Wait -For Heartbeat -Timeout 900
    Wait-LabWindowsGuest -VMName $VMName -Credential $Credential -TimeoutMinutes 20 | Out-Null
}

function Get-LabSshPaths {
    $dir = Join-Path $script:LabRoot 'ssh'
    @{ Dir = $dir; Key = Join-Path $dir 'id_ed25519'; Pub = Join-Path $dir 'id_ed25519.pub'; KnownHosts = Join-Path $dir 'known_hosts' }
}

function Initialize-LabSshKey {
    $p = Get-LabSshPaths
    if (-not (Test-Path $p.Dir)) { New-Item -ItemType Directory -Path $p.Dir -Force | Out-Null }
    $sshKeygen = Join-Path $env:SystemRoot 'System32\OpenSSH\ssh-keygen.exe'
    if (-not (Test-Path $sshKeygen)) {
        Write-LabLog 'Installing OpenSSH client capability.'
        Add-WindowsCapability -Online -Name 'OpenSSH.Client~~~~0.0.1.0' | Out-Null
    }
    if (-not (Test-Path $p.Key)) {
        # Windows PowerShell 5.1 drops empty-string native arguments; '""' passes an empty passphrase.
        & $sshKeygen -q -t ed25519 -N '""' -f $p.Key -C 'modernhotel-lab-host' | Out-Null
        if (-not (Test-Path $p.Key)) { throw 'ssh-keygen failed to create the lab SSH key.' }
    }
    # Private key readable only by SYSTEM and Administrators (OpenSSH refuses keys with broad ACLs).
    icacls.exe $p.Dir /inheritance:r /grant:r 'SYSTEM:(OI)(CI)F' 'Administrators:(OI)(CI)F' | Out-Null
    icacls.exe $p.Key /inheritance:r /grant:r 'SYSTEM:F' 'Administrators:F' | Out-Null
    return (Get-Content $p.Pub -Raw).Trim()
}

function Invoke-LabSsh {
    <# Runs a bash script on a Linux guest as root via sudo, feeding it through stdin (secrets never on the command line). #>
    param(
        [Parameter(Mandatory)][string]$HostName,
        [Parameter(Mandatory)][string]$User,
        [Parameter(Mandatory)][string]$Script,
        [switch]$IgnoreExitCode
    )
    $p = Get-LabSshPaths
    $ssh = Join-Path $env:SystemRoot 'System32\OpenSSH\ssh.exe'
    $tmpIn = Join-Path $p.Dir ([guid]::NewGuid().ToString() + '.in')
    try {
        [IO.File]::WriteAllText($tmpIn, ($Script -replace "`r`n", "`n"), (New-Object System.Text.UTF8Encoding($false)))
        $sshArgs = @('-i', $p.Key, '-o', 'BatchMode=yes', '-o', 'StrictHostKeyChecking=no', '-o', "UserKnownHostsFile=$($p.KnownHosts)",
            '-o', 'ConnectTimeout=15', '-o', 'ServerAliveInterval=30', "$User@$HostName", 'sudo bash -s')
        $proc = Start-Process -FilePath $ssh -ArgumentList $sshArgs -RedirectStandardInput $tmpIn -RedirectStandardOutput "$tmpIn.out" -RedirectStandardError "$tmpIn.err" -NoNewWindow -Wait -PassThru
        $out = @(); if (Test-Path "$tmpIn.out") { $out += Get-Content "$tmpIn.out" }
        $err = @(); if (Test-Path "$tmpIn.err") { $err += Get-Content "$tmpIn.err" | Where-Object { $_ -notmatch 'Warning: Permanently added' } }
        foreach ($l in $out) { Write-LabLog "[$HostName] $l" }
        foreach ($l in $err) { Write-LabLog "[$HostName] $l" -Level WARN }
        if (-not $IgnoreExitCode -and $proc.ExitCode -ne 0) { throw "SSH script on $HostName failed with exit code $($proc.ExitCode)" }
        return $proc.ExitCode
    }
    finally {
        # The stdin file may contain secrets: delete it immediately.
        Remove-Item $tmpIn, "$tmpIn.out", "$tmpIn.err" -Force -ErrorAction SilentlyContinue
    }
}

function Copy-LabScp {
    param([Parameter(Mandatory)][string]$HostName, [Parameter(Mandatory)][string]$User, [Parameter(Mandatory)][string]$Path, [string]$RemotePath = '/tmp/')
    $p = Get-LabSshPaths
    $scp = Join-Path $env:SystemRoot 'System32\OpenSSH\scp.exe'
    & $scp -i $p.Key -o BatchMode=yes -o StrictHostKeyChecking=no -o "UserKnownHostsFile=$($p.KnownHosts)" $Path "$User@${HostName}:$RemotePath" 2>&1 |
        Where-Object { $_ -notmatch 'Warning: Permanently added' } | ForEach-Object { Write-LabLog "scp: $_" }
    if ($LASTEXITCODE -ne 0) { throw "scp of $Path to $HostName failed ($LASTEXITCODE)" }
}

function Wait-LabLinuxGuest {
    param([Parameter(Mandatory)][string]$IP, [Parameter(Mandatory)][string]$User, [int]$TimeoutMinutes = 30)
    $deadline = (Get-Date).AddMinutes($TimeoutMinutes)
    while ((Get-Date) -lt $deadline) {
        if (Test-NetConnection -ComputerName $IP -Port 22 -InformationLevel Quiet -WarningAction SilentlyContinue) {
            try {
                # cloud-init status --wait blocks until first-boot provisioning (packages) is done.
                $code = Invoke-LabSsh -HostName $IP -User $User -Script 'cloud-init status --wait >/dev/null 2>&1 || true; echo ready' -IgnoreExitCode
                if ($code -eq 0) { Write-LabLog "$IP reachable over SSH and cloud-init finished." -Level OK; return $true }
            }
            catch { Write-LabLog "SSH to $IP not ready: $($_.Exception.Message)" }
        }
        Start-Sleep -Seconds 20
    }
    throw "Linux guest $IP not reachable over SSH within $TimeoutMinutes minutes (check the VM console; cloud-init seed ISO attached?)."
}

function ConvertTo-LabBase64 {
    param([Parameter(Mandatory)][string]$Value)
    [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($Value))
}

# ----------------------------------------------------------------------------------------------------------------
# Status
# ----------------------------------------------------------------------------------------------------------------
function Test-LabSmoke {
    param([Parameter(Mandatory)][object[]]$Tests)
    $results = foreach ($t in $Tests) {
        $ok = $false; $detail = ''
        try {
            if ($t.Type -eq 'Http') {
                $r = Invoke-WebRequest -Uri $t.Url -UseBasicParsing -TimeoutSec 20
                # PS 5.1 returns byte[] for content types it doesn't treat as text (e.g. Spring's actuator+json).
                $body = $r.Content
                if ($body -is [byte[]]) { $body = [System.Text.Encoding]::UTF8.GetString($body) }
                $ok = ($r.StatusCode -eq 200) -and ([string]$body -like "*$($t.Expect)*")
                $detail = "HTTP $($r.StatusCode)"
                if ($r.StatusCode -eq 200 -and -not $ok) { $detail += " (expected '$($t.Expect)' not in response)" }
            }
            else {
                $ok = Test-NetConnection -ComputerName $t.Host -Port $t.Port -InformationLevel Quiet -WarningAction SilentlyContinue
                $detail = "TCP $($t.Port)"
            }
        }
        catch { $detail = $_.Exception.Message }
        [pscustomobject]@{ Test = $t.Name; Passed = [bool]$ok; Detail = $detail }
    }
    return $results
}

Export-ModuleMember -Function *
