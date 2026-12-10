#Requires -Version 5.1
<#
.SYNOPSIS
  Bootstraps hotel-legacy-phys: a Windows Server 2016 Azure VM that plays a PHYSICAL on-premises server running the
  legacy hotel front-end (ASP.NET MVC 5 / .NET Framework 4.8) in standalone XML data mode.
.DESCRIPTION
  Used for the agent-based migration scenario (docs/06b-agent-based-physical.md): discover it with the physical-server
  appliance or the Collector, then replicate it with the Mobility service + replication appliance.

  -Mode Register (Custom Script Extension): copies this script to C:\LabPhys, registers a SYSTEM startup task and
                 starts it, then returns so the extension finishes quickly.
  -Mode Run      (scheduled task): idempotent, resumable steps logged to C:\LabPhys\logs\setup.log; survives the
                 .NET Framework 4.8 reboot. Status in C:\LabPhys\state.json.
  No secrets are used: the app runs in XML data mode (no database).
#>
[CmdletBinding()]
param(
    [ValidateSet('Register', 'Run')][string]$Mode = 'Run',
    [string]$AppReleaseRepo = 'babson44/ModernHotel-Catalyst-Lab',
    [string]$AppReleaseTag = 'v0.1.4'
)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

$Root = 'C:\LabPhys'
$TaskName = 'ModernHotelPhysicalSetup'
$SitePath = 'C:\inetpub\hotelweb'
New-Item -ItemType Directory -Path $Root, "$Root\logs", "$Root\downloads" -Force | Out-Null
$LogFile = "$Root\logs\setup.log"
function Log([string]$Message, [string]$Level = 'INFO') {
    $line = '{0:yyyy-MM-ddTHH:mm:ssZ} [{1}] {2}' -f (Get-Date).ToUniversalTime(), $Level, $Message
    Add-Content -Path $LogFile -Value $line
    # Write-Host (not Write-Output) so log lines never leak into function return values (e.g. Get-File).
    Write-Host $line
}

if ($Mode -eq 'Register') {
    $target = Join-Path $Root 'Initialize-PhysicalServer.ps1'
    Copy-Item -Path $PSCommandPath -Destination $target -Force
    @{ AppReleaseRepo = $AppReleaseRepo; AppReleaseTag = $AppReleaseTag } | ConvertTo-Json | Set-Content "$Root\config.json" -Encoding UTF8
    $action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -ExecutionPolicy Bypass -File `"$target`" -Mode Run"
    $trigger = New-ScheduledTaskTrigger -AtStartup
    $principal = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Hours 3) -StartWhenAvailable
    Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Force | Out-Null
    Start-ScheduledTask -TaskName $TaskName
    Log "Registered and started scheduled task $TaskName (release $AppReleaseRepo@$AppReleaseTag)." 'OK'
    exit 0
}

# ------------------------------------------------------------------------------------------------- Run mode
if (Test-Path "$Root\config.json") {
    $cfg = Get-Content "$Root\config.json" -Raw | ConvertFrom-Json
    $AppReleaseRepo = $cfg.AppReleaseRepo; $AppReleaseTag = $cfg.AppReleaseTag
}
$statePath = "$Root\state.json"
$state = @{}
if (Test-Path $statePath) { (Get-Content $statePath -Raw | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $state[$_.Name] = $_.Value } }
function Save-State { $state['UpdatedUtc'] = (Get-Date).ToUniversalTime().ToString('o'); $state | ConvertTo-Json | Set-Content $statePath -Encoding UTF8 }
if ($state['Status'] -eq 'Completed') { Log 'Setup already completed; nothing to do.'; exit 0 }

function Get-File([string]$Url, [string]$Path, [int64]$MinBytes = 10000) {
    if ((Test-Path $Path) -and (Get-Item $Path).Length -ge $MinBytes) { return $Path }
    for ($i = 1; $i -le 5; $i++) {
        try {
            Log "Downloading $Url (attempt $i)"
            Invoke-WebRequest -Uri $Url -OutFile $Path -UseBasicParsing -Headers @{ 'User-Agent' = 'ModernHotelLab' }
            if ((Get-Item $Path).Length -ge $MinBytes) { return $Path }
            throw "Downloaded file is smaller than $MinBytes bytes."
        }
        catch { Log "Download failed: $($_.Exception.Message)" 'WARN'; Start-Sleep -Seconds (15 * $i) }
    }
    throw "Could not download $Url"
}

function Get-AssetUrl([string]$Asset) {
    if ($AppReleaseTag -eq 'latest') { return "https://github.com/$AppReleaseRepo/releases/latest/download/$Asset" }
    "https://github.com/$AppReleaseRepo/releases/download/$AppReleaseTag/$Asset"
}

try {
    $state['Status'] = 'Running'; Save-State

    # 1. Remote management: RDP, WinRM, WMI, ICMP (needed for appliance / Collector discovery) -------------------
    if (-not $state['Remoting']) {
        Log 'Enabling WinRM, RDP, WMI and ICMP'
        Set-ItemProperty 'HKLM:\System\CurrentControlSet\Control\Terminal Server' -Name fDenyTSConnections -Value 0
        Enable-PSRemoting -Force -SkipNetworkProfileCheck | Out-Null
        Set-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' -Name LocalAccountTokenFilterPolicy -Value 1 -Type DWord
        foreach ($g in 'Remote Desktop', 'Windows Remote Management', 'Windows Management Instrumentation (WMI)', 'File and Printer Sharing') {
            Get-NetFirewallRule -DisplayGroup $g -ErrorAction SilentlyContinue | Set-NetFirewallRule -Enabled True -Profile Any
        }
        if (-not (Get-NetFirewallRule -Name 'Lab-ICMPv4' -ErrorAction SilentlyContinue)) {
            New-NetFirewallRule -Name 'Lab-ICMPv4' -DisplayName 'Lab ICMPv4 echo' -Protocol ICMPv4 -IcmpType 8 -Direction Inbound -Action Allow -Profile Any | Out-Null
        }
        $state['Remoting'] = $true; Save-State
    }

    # 2. .NET Framework 4.8 (WS2016 ships 4.6.2) -------------------------------------------------------------------
    $release = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\NET Framework Setup\NDP\v4\Full' -ErrorAction SilentlyContinue).Release
    if (-not $release -or $release -lt 528040) {
        if ([int]$state['DotNetAttempts'] -ge 2) { throw ".NET Framework 4.8 still not detected after 2 install attempts (Release=$release)." }
        $state['DotNetAttempts'] = [int]$state['DotNetAttempts'] + 1; Save-State
        $exe = Get-File 'https://go.microsoft.com/fwlink/?linkid=2088631' "$Root\downloads\ndp48-x86-x64-allos-enu.exe" 100000000
        Log "Installing .NET Framework 4.8 (Release=$release)"
        $p = Start-Process -FilePath $exe -ArgumentList '/q /norestart' -Wait -PassThru
        if ($p.ExitCode -in 1641, 3010) { Log '.NET 4.8 needs a reboot; restarting (the task resumes at startup).'; Save-State; Restart-Computer -Force; exit 0 }
        if ($p.ExitCode -ne 0) { throw ".NET Framework 4.8 installer exit code $($p.ExitCode)" }
    }

    # 3. IIS + ASP.NET 4.x ------------------------------------------------------------------------------------------
    $features = 'Web-Server', 'Web-Asp-Net45', 'Web-Net-Ext45', 'Web-ISAPI-Ext', 'Web-ISAPI-Filter', 'Web-Default-Doc',
        'Web-Http-Errors', 'Web-Static-Content', 'Web-Http-Logging', 'Web-Request-Monitor', 'Web-Filtering', 'Web-Mgmt-Console'
    $r = Install-WindowsFeature -Name $features
    if ($r.RestartNeeded -eq 'Yes') { Log 'IIS install needs a reboot; restarting.'; Restart-Computer -Force; exit 0 }
    Import-Module WebAdministration

    # 4. Deploy the legacy front-end (XML data mode, no database) ---------------------------------------------------
    if (-not $state['AppDeployed']) {
        $zip = Get-File (Get-AssetUrl 'hotel-web-legacy.zip') "$Root\downloads\hotel-web-legacy.zip" 100000
        if (Test-Path $SitePath) { Remove-Item $SitePath -Recurse -Force }
        New-Item -ItemType Directory -Path $SitePath -Force | Out-Null
        Expand-Archive -Path $zip -DestinationPath $SitePath -Force
        $webConfig = Join-Path $SitePath 'Web.config'
        if (-not (Test-Path $webConfig)) { throw 'Web.config not found at the zip root.' }
        [xml]$x = Get-Content $webConfig -Raw
        # Not $mode: PowerShell names are case-insensitive, so it would collide with the [ValidateSet] $Mode parameter.
        $dataModeSetting = $x.configuration.appSettings.add | Where-Object key -eq 'HotelDataMode'
        if ($dataModeSetting) { $dataModeSetting.value = 'Xml' }
        $hotelNameSetting = $x.configuration.appSettings.add | Where-Object key -eq 'HotelName'
        if ($hotelNameSetting) { $hotelNameSetting.value = 'Grand Azure Hotel - Reporting (physical server)' }
        $x.Save($webConfig)

        if (-not (Test-Path 'IIS:\AppPools\HotelWeb')) { New-WebAppPool -Name 'HotelWeb' | Out-Null }
        Set-ItemProperty 'IIS:\AppPools\HotelWeb' -Name managedRuntimeVersion -Value 'v4.0'
        Set-ItemProperty 'IIS:\AppPools\HotelWeb' -Name managedPipelineMode -Value 0
        icacls.exe $SitePath /grant 'IIS APPPOOL\HotelWeb:(OI)(CI)RX' /T /Q | Out-Null
        $appData = Join-Path $SitePath 'App_Data'
        New-Item -ItemType Directory -Path $appData -Force | Out-Null
        icacls.exe $appData /grant 'IIS APPPOOL\HotelWeb:(OI)(CI)M' /T /Q | Out-Null
        Set-ItemProperty 'IIS:\Sites\Default Web Site' -Name physicalPath -Value $SitePath
        Set-ItemProperty 'IIS:\Sites\Default Web Site' -Name applicationPool -Value 'HotelWeb'
        Restart-WebAppPool -Name 'HotelWeb' -ErrorAction SilentlyContinue
        Start-Website -Name 'Default Web Site' -ErrorAction SilentlyContinue
        if (-not (Get-NetFirewallRule -Name 'Lab-HTTP-80' -ErrorAction SilentlyContinue)) {
            New-NetFirewallRule -Name 'Lab-HTTP-80' -DisplayName 'Hotel web (TCP 80)' -Protocol TCP -LocalPort 80 -Direction Inbound -Action Allow -Profile Any | Out-Null
        }
        $state['AppDeployed'] = $true; Save-State
    }

    # 5. Health check -----------------------------------------------------------------------------------------------
    $ok = $false
    for ($i = 0; $i -lt 12 -and -not $ok; $i++) {
        try {
            $resp = Invoke-WebRequest -Uri 'http://localhost/health' -UseBasicParsing -TimeoutSec 60
            Log "GET /health -> $($resp.StatusCode): $($resp.Content)"
            $ok = $resp.Content -like 'OK*'
        }
        catch { Start-Sleep -Seconds 10 }
    }
    if (-not $ok) { throw 'The legacy front-end did not return OK on /health.' }

    $state.Remove('Error'); $state['Status'] = 'Completed'; Save-State
    Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction SilentlyContinue
    Log 'hotel-legacy-phys is ready: http://localhost/ (discover it as a physical server - docs/06b-agent-based-physical.md).' 'OK'
}
catch {
    $state['Status'] = 'Failed'; $state['Error'] = $_.Exception.Message; Save-State
    Log "Setup failed: $($_.Exception.Message). Re-run: Start-ScheduledTask -TaskName $TaskName" 'ERROR'
    exit 1
}
