#Requires -Version 5.1
<#
.SYNOPSIS
  Installs SQL Server Express (2016 SP3 for the end-of-support story; falls back to whatever package the host
  downloaded), creates HotelDb from the release script and a least-privilege SQL login for the apps.
.NOTES
  'sa' gets a random throw-away password and is then DISABLED. The app password arrives as a parameter over
  PowerShell Direct (VMBus) and is never written to disk.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$InstallerPath,
    [Parameter(Mandatory)][string]$DatabaseScript,
    [string]$AppLogin = 'hotel_app',
    [Parameter(Mandatory)][string]$AppPassword
)
$ErrorActionPreference = 'Stop'

function New-RandomPassword {
    $chars = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789'.ToCharArray()
    $bytes = New-Object byte[] 28
    [System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
    'Aa1!' + (-join ($bytes | ForEach-Object { $chars[$_ % $chars.Length] }))
}

function Invoke-Sql {
    param([string]$Sql, [string]$Database = 'master')
    $cn = New-Object System.Data.SqlClient.SqlConnection("Data Source=localhost;Initial Catalog=$Database;Integrated Security=SSPI;Connect Timeout=30")
    $cn.Open()
    try {
        # Split batches on GO lines (the release script is generated for sqlcmd/SSMS).
        $batches = [regex]::Split($Sql, '^\s*GO\s*(?:--.*)?$', [Text.RegularExpressions.RegexOptions]::Multiline -bor [Text.RegularExpressions.RegexOptions]::IgnoreCase)
        foreach ($b in $batches) {
            if ([string]::IsNullOrWhiteSpace($b)) { continue }
            $cmd = $cn.CreateCommand()
            $cmd.CommandText = $b
            $cmd.CommandTimeout = 600
            [void]$cmd.ExecuteNonQuery()
        }
    }
    finally { $cn.Close() }
}

# --- Install --------------------------------------------------------------------------------------------------
$svc = Get-Service -Name 'MSSQLSERVER' -ErrorAction SilentlyContinue
if (-not $svc) {
    $extract = 'C:\LabSetup\sqlsetup'
    if (-not (Test-Path (Join-Path $extract 'setup.exe'))) {
        "Extracting $InstallerPath"
        $p = Start-Process -FilePath $InstallerPath -ArgumentList "/q /x:`"$extract`"" -Wait -PassThru
        if (-not (Test-Path (Join-Path $extract 'setup.exe'))) { throw "SQL package extraction failed (exit $($p.ExitCode))." }
    }
    $saPw = New-RandomPassword
    $setupArgs = @(
        '/Q', '/ACTION=Install', '/FEATURES=SQLEngine', '/INSTANCENAME=MSSQLSERVER',
        '/SQLSVCACCOUNT="NT Service\MSSQLSERVER"', '/SQLSYSADMINACCOUNTS="BUILTIN\Administrators"',
        '/SECURITYMODE=SQL', "/SAPWD=`"$saPw`"", '/TCPENABLED=1', '/NPENABLED=0',
        '/IACCEPTSQLSERVERLICENSETERMS', '/UPDATEENABLED=False', '/SQLTELSVCSTARTUPTYPE=Disabled'
    )
    'Installing SQL Server Express (default instance, mixed mode)... this takes 10-20 minutes'
    $p = Start-Process -FilePath (Join-Path $extract 'setup.exe')     -ArgumentList $setupArgs -Wait -PassThru
        $saPw = $null; $setupArgs = $null
    if ($p.ExitCode -eq 3010) { 'SQL setup requested a reboot' }
    elseif ($p.ExitCode -ne 0) {
        $summary = Get-ChildItem 'C:\Program Files\Microsoft SQL Server\*\Setup Bootstrap\Log\Summary.txt' -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($summary) { Get-Content $summary.FullName -TotalCount 40 }
        throw "SQL Server setup failed with exit code $($p.ExitCode)."
    }
    Remove-Item $extract -Recurse -Force -ErrorAction SilentlyContinue
    if ($p.ExitCode -eq 3010) { 'REBOOT_REQUIRED'; return }
}

# --- Network: static TCP 1433 on all IPs, firewall ------------------------------------------------------------
$instKey = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Microsoft SQL Server\Instance Names\SQL').MSSQLSERVER
$tcpKey = "HKLM:\SOFTWARE\Microsoft\Microsoft SQL Server\$instKey\MSSQLServer\SuperSocketNetLib\Tcp"
Set-ItemProperty -Path $tcpKey -Name Enabled -Value 1
Set-ItemProperty -Path "$tcpKey\IPAll" -Name TcpPort -Value '1433'
Set-ItemProperty -Path "$tcpKey\IPAll" -Name TcpDynamicPorts -Value ''
Restart-Service -Name MSSQLSERVER -Force
Set-Service -Name SQLBrowser -StartupType Disabled -ErrorAction SilentlyContinue
if (-not (Get-NetFirewallRule -Name 'Lab-SQL-1433' -ErrorAction SilentlyContinue)) {
    New-NetFirewallRule -Name 'Lab-SQL-1433' -DisplayName 'SQL Server (TCP 1433)' -Protocol TCP -LocalPort 1433 -Direction Inbound -Action Allow -Profile Any | Out-Null
}
for ($i = 0; $i -lt 30; $i++) {
    try { Invoke-Sql -Sql 'SELECT 1'; break } catch { Start-Sleep -Seconds 5 }
}

# --- Database + least-privilege login ---------------------------------------------------------------------------
'Creating HotelDb from release script'
Invoke-Sql -Sql (Get-Content -Path $DatabaseScript -Raw)

$escapedPw = $AppPassword.Replace("'", "''")
Invoke-Sql -Sql @"
IF NOT EXISTS (SELECT 1 FROM sys.server_principals WHERE name = N'$AppLogin')
    CREATE LOGIN [$AppLogin] WITH PASSWORD = N'$escapedPw', CHECK_POLICY = ON, CHECK_EXPIRATION = OFF, DEFAULT_DATABASE = [HotelDb];
ELSE
    ALTER LOGIN [$AppLogin] WITH PASSWORD = N'$escapedPw';
"@
Invoke-Sql -Database 'HotelDb' -Sql @"
IF NOT EXISTS (SELECT 1 FROM sys.database_principals WHERE name = N'$AppLogin')
    CREATE USER [$AppLogin] FOR LOGIN [$AppLogin];
ALTER ROLE db_datareader ADD MEMBER [$AppLogin];
ALTER ROLE db_datawriter ADD MEMBER [$AppLogin];
GRANT EXECUTE TO [$AppLogin];
"@
# Disable sa (admins use Windows authentication; the apps use the dedicated login).
Invoke-Sql -Sql 'ALTER LOGIN [sa] DISABLE;'
$AppPassword = $null; $escapedPw = $null

$version = (New-Object System.Data.SqlClient.SqlConnection('Data Source=localhost;Integrated Security=SSPI')) | ForEach-Object {
    $_.Open(); $c = $_.CreateCommand(); $c.CommandText = "SELECT CAST(SERVERPROPERTY('ProductVersion') AS nvarchar(64)) + ' ' + CAST(SERVERPROPERTY('Edition') AS nvarchar(128))"; $v = $c.ExecuteScalar(); $_.Close(); $v
}
"SQL Server ready: $version; HotelDb created; login $AppLogin granted read/write/execute; sa disabled."
Remove-Item $DatabaseScript, $InstallerPath -Force -ErrorAction SilentlyContinue
