#Requires -Version 5.1
<#
.SYNOPSIS
  Base configuration of a Windows lab guest (runs inside the guest via PowerShell Direct from the host).
.DESCRIPTION
  Static IPv4 + DNS, IPv6 off, Private network profile, WinRM (appliance discovery), RDP, WMI/file-sharing firewall
  rules, SAN policy OnlineAll, removes the unattend file. Everything here matches the Azure Catalyst Hyper-V migration
  requirements (no Secure Boot is set by the host; no BitLocker, no NIC teaming, IPv4 only).
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$IPAddress,
    [Parameter(Mandatory)][int]$PrefixLength,
    [Parameter(Mandatory)][string]$Gateway,
    [Parameter(Mandatory)][string]$DnsServer,
    [Parameter(Mandatory)][string]$DnsSuffix
)
$ErrorActionPreference = 'Stop'

# --- Network: static IPv4 on the single NIC ---------------------------------------------------------------------
$nic = Get-NetAdapter | Where-Object Status -eq 'Up' | Sort-Object ifIndex | Select-Object -First 1
if (-not $nic) { $nic = Get-NetAdapter | Sort-Object ifIndex | Select-Object -First 1 }
$current = Get-NetIPAddress -InterfaceIndex $nic.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue
if (-not ($current | Where-Object { $_.IPAddress -eq $IPAddress -and $_.PrefixOrigin -eq 'Manual' })) {
    Set-NetIPInterface -InterfaceIndex $nic.ifIndex -Dhcp Disabled
    $current | Remove-NetIPAddress -Confirm:$false -ErrorAction SilentlyContinue
    Get-NetRoute -InterfaceIndex $nic.ifIndex -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue | Remove-NetRoute -Confirm:$false -ErrorAction SilentlyContinue
    New-NetIPAddress -InterfaceIndex $nic.ifIndex -IPAddress $IPAddress -PrefixLength $PrefixLength -DefaultGateway $Gateway | Out-Null
}
Set-DnsClientServerAddress -InterfaceIndex $nic.ifIndex -ServerAddresses $DnsServer
Set-DnsClient -InterfaceIndex $nic.ifIndex -ConnectionSpecificSuffix $DnsSuffix -RegisterThisConnectionsAddress $false
Set-DnsClientGlobalSetting -SuffixSearchList @($DnsSuffix)
Set-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters' -Name 'NV Domain' -Value $DnsSuffix
Disable-NetAdapterBinding -Name $nic.Name -ComponentID ms_tcpip6 -ErrorAction SilentlyContinue
"Network: $IPAddress/$PrefixLength gw $Gateway dns $DnsServer"

# --- Network profile + remoting ---------------------------------------------------------------------------------
Start-Sleep -Seconds 5
Get-NetConnectionProfile | Set-NetConnectionProfile -NetworkCategory Private -ErrorAction SilentlyContinue
Enable-PSRemoting -Force -SkipNetworkProfileCheck | Out-Null
Set-Item -Path WSMan:\localhost\Service\Auth\Basic -Value $false
# Local admin accounts over WinRM/WMI (appliance discovery and dependency analysis use the guest's local admin).
New-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' -Name LocalAccountTokenFilterPolicy -Value 1 -PropertyType DWord -Force | Out-Null

# --- RDP + firewall (all profiles; the lab network is internal/NAT only) -----------------------------------------
Set-ItemProperty -Path 'HKLM:\System\CurrentControlSet\Control\Terminal Server' -Name fDenyTSConnections -Value 0
Set-ItemProperty -Path 'HKLM:\System\CurrentControlSet\Control\Terminal Server\WinStations\RDP-Tcp' -Name UserAuthentication -Value 1
foreach ($group in 'Remote Desktop', 'Windows Remote Management', 'Windows Management Instrumentation (WMI)', 'File and Printer Sharing') {
    Enable-NetFirewallRule -DisplayGroup $group -ErrorAction SilentlyContinue
    Get-NetFirewallRule -DisplayGroup $group -ErrorAction SilentlyContinue | Set-NetFirewallRule -Profile Any -ErrorAction SilentlyContinue
}
# ICMP echo for troubleshooting from the host
if (-not (Get-NetFirewallRule -Name 'Lab-ICMPv4-In' -ErrorAction SilentlyContinue)) {
    New-NetFirewallRule -Name 'Lab-ICMPv4-In' -DisplayName 'Lab - ICMPv4 echo' -Protocol ICMPv4 -IcmpType 8 -Direction Inbound -Action Allow -Profile Any | Out-Null
}

# --- Migration readiness ----------------------------------------------------------------------------------------
# SAN policy OnlineAll so data disks come online after migration to Azure.
$dp = Join-Path $env:TEMP 'san.txt'
Set-Content -Path $dp -Value 'san policy=OnlineAll' -Encoding ASCII
diskpart.exe /s $dp | Out-Null
Remove-Item $dp -Force
# Time zone UTC, high-performance power plan, no hibernation (Azure VM friendly)
tzutil.exe /s 'UTC'
powercfg.exe /setactive 8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c 2>$null
powercfg.exe /hibernate off 2>$null

# --- Clean-up: unattend files may contain the (encoded) admin password -----------------------------------------
foreach ($f in "$env:WINDIR\Panther\unattend.xml", "$env:WINDIR\Panther\Unattend\unattend.xml", "$env:WINDIR\System32\Sysprep\unattend.xml") {
    if (Test-Path $f) { Remove-Item $f -Force -ErrorAction SilentlyContinue }
}

# --- Evaluation licence activation (best effort; needs internet) -------------------------------------------------
try { cscript.exe //nologo "$env:WINDIR\System32\slmgr.vbs" /ato | Out-Null } catch { }

"Initialize-Guest completed on $env:COMPUTERNAME"
