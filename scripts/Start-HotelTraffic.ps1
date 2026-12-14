#Requires -Version 5.1
<#
.SYNOPSIS
  Read-only "users" for the Grand Azure Hotel so Azure Catalyst agentless dependency analysis has connections to map.

.DESCRIPTION
  The Catalyst appliance polls each server's active TCP connections every 5 minutes. Without users, the Windows tiers
  have no open connections and the dependency map only shows hotel-java -> hotel-pg (Tomcat keeps its pool open).

  Every -IntervalSeconds this script calls (GET only, nothing is written):
    hotel-web  /Reservations/QuoteJson  -> hotel-web -> hotel-sql:1433 and hotel-web -> hotel-svc:80 -> hotel-sql:1433
    hotel-web  /Rooms, /Guests          -> hotel-web -> hotel-sql:1433
    hotel-java /loyalty/api/members     -> hotel-java -> hotel-pg:5432

  -Install    registers the SYSTEM scheduled task 'ModernHotelTraffic' (at startup) and starts it now
  -Uninstall  stops and removes the task
  (no switch) runs the loop in the current window (Ctrl+C to stop)

.EXAMPLE
  C:\Lab\scripts\Start-HotelTraffic.ps1 -Install
#>
[CmdletBinding(DefaultParameterSetName = 'Run')]
param(
    [Parameter(ParameterSetName = 'Install')][switch]$Install,
    [Parameter(ParameterSetName = 'Uninstall')][switch]$Uninstall,
    [ValidateRange(10, 600)][int]$IntervalSeconds = 30,
    [string]$WebBase = 'http://192.168.10.11',
    [string]$JavaBase = 'http://192.168.10.14:8080'
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$TaskName = 'ModernHotelTraffic'
$LogFile = 'C:\Lab\logs\traffic.log'

if ($Install -or $Uninstall) {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    if (-not (New-Object Security.Principal.WindowsPrincipal $id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw 'Run this from an elevated (Administrator) PowerShell.'
    }
    Stop-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
    Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction SilentlyContinue
    if ($Uninstall) { Write-Output "Removed scheduled task $TaskName."; return }

    $self = $MyInvocation.MyCommand.Path
    $action = New-ScheduledTaskAction -Execute 'powershell.exe' `
        -Argument "-NoProfile -ExecutionPolicy Bypass -File `"$self`" -IntervalSeconds $IntervalSeconds -WebBase $WebBase -JavaBase $JavaBase"
    $trigger = New-ScheduledTaskTrigger -AtStartup
    $trigger.Delay = 'PT5M'
    $principal = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
    $settings = New-ScheduledTaskSettingsSet -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew `
        -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable `
        -RestartCount 999 -RestartInterval (New-TimeSpan -Minutes 1)
    Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Force | Out-Null
    Start-ScheduledTask -TaskName $TaskName
    Write-Output "Scheduled task $TaskName registered and started (every $IntervalSeconds s). Log: $LogFile"
    return
}

function Write-TrafficLog([string]$Message) {
    try {
        $dir = Split-Path $LogFile
        if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        if ((Test-Path $LogFile) -and (Get-Item $LogFile).Length -gt 1MB) { Move-Item $LogFile "$LogFile.old" -Force }
        Add-Content -Path $LogFile -Value ('{0} {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message)
    }
    catch { Write-Verbose "Could not write $LogFile : $($_.Exception.Message)" }
    Write-Output $Message
}

# Business date in the seed data is 2025-07-23; quotes for rooms 1-4 exercise SQL + the WCF rates service.
$targets = @(
    "$WebBase/Reservations/QuoteJson?roomId={0}&checkIn=2025-07-24&checkOut=2025-07-27&guests=2"
    "$WebBase/Rooms"
    "$WebBase/Guests"
    "$JavaBase/loyalty/api/members"
)

Write-TrafficLog "Traffic generator started (every $IntervalSeconds s): $($targets -join ' | ')"
$ok = 0; $fail = 0; $i = 0; $lastError = ''
while ($true) {
    $i++
    foreach ($t in $targets) {
        $url = $t -f (($i % 4) + 1)
        try { Invoke-WebRequest -Uri $url -UseBasicParsing -TimeoutSec 20 | Out-Null; $ok++ }
        catch { $fail++; $lastError = "$url -> $($_.Exception.Message)" }
    }
    if ($i % 20 -eq 0) {
        $msg = "ok=$ok fail=$fail"
        if ($fail -gt 0) { $msg += "  last error: $lastError" }
        Write-TrafficLog $msg
        $ok = 0; $fail = 0
    }
    Start-Sleep -Seconds $IntervalSeconds
}
