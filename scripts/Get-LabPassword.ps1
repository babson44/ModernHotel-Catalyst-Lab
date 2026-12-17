#Requires -Version 5.1
<#
.SYNOPSIS
  Shows the lab passwords stored in Key Vault, even when the portal cannot list the secrets.
.DESCRIPTION
  On internal / MCAPS subscriptions an Azure Policy turns off public network access on every Key Vault, so the
  portal (which browses the vault from your laptop, not through Bastion) shows "public network access is disabled"
  and you cannot read lab-admin-password before you can log on to the host.

  This script asks the Hyper-V host to read the secret for you with "az vm run-command": the command runs on the
  host, which reaches the vault through its private endpoint with its managed identity. Nothing is installed.
  Run it in Azure Cloud Shell (PowerShell) or anywhere the Azure CLI is signed in. The host VM must be running
  (auto-shutdown stops it at 19:00 by default; the script offers to start it).

  Note: the value is returned in the run-command output, which Azure keeps in the VM's run-command history.
.EXAMPLE
  ./scripts/Get-LabPassword.ps1 -ResourceGroup rg-hotel-lab
.EXAMPLE
  ./scripts/Get-LabPassword.ps1 -ResourceGroup rg-hotel-lab -All
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$ResourceGroup,
    [string]$SubscriptionId,
    [string]$VmName,
    [string]$SecretName = 'lab-admin-password',
    [switch]$All
)
$ErrorActionPreference = 'Stop'
if (-not (Get-Command az -ErrorAction SilentlyContinue)) { throw 'Azure CLI (az) is required (or use Azure Cloud Shell).' }
if ($SubscriptionId) { az account set --subscription $SubscriptionId | Out-Null }

$kv = az keyvault list -g $ResourceGroup --query "[?starts_with(name,'kv-')].name | [0]" -o tsv
if (-not $kv) { throw "No lab Key Vault (kv-*) found in resource group $ResourceGroup." }
if (-not $VmName) { $VmName = az vm list -g $ResourceGroup --query "[?ends_with(name,'-hv')].name | [0]" -o tsv }
if (-not $VmName) { throw "No Hyper-V host (vm-*-hv) found in resource group $ResourceGroup. Use -VmName." }

$power = az vm get-instance-view -g $ResourceGroup -n $VmName --query "instanceView.statuses[?starts_with(code,'PowerState/')].code | [0]" -o tsv
if ($power -ne 'PowerState/running') {
    $answer = Read-Host "$VmName is $($power -replace 'PowerState/','') - start it now? (y/n)"
    if ($answer -notmatch '^[Yy]') { throw 'The host must be running to read the secret.' }
    az vm start -g $ResourceGroup -n $VmName | Out-Null
}

$names = if ($All) { @('lab-admin-password', 'hotel-sql-app-password', 'loyalty-pg-app-password') } else { @($SecretName) }
$quoted = ($names | ForEach-Object { "'$_'" }) -join ','
# Runs on the host. Uses only IMDS + the Key Vault REST API, so it works even if the lab bootstrap failed early.
$remote = @"
`$ErrorActionPreference = 'Stop'
`$tok = (Invoke-RestMethod -Headers @{ Metadata = 'true' } -UseBasicParsing -Uri 'http://169.254.169.254/metadata/identity/oauth2/token?api-version=2018-02-01&resource=https%3A%2F%2Fvault.azure.net').access_token
foreach (`$n in @($quoted)) {
    try { `$v = (Invoke-RestMethod -Headers @{ Authorization = "Bearer `$tok" } -UseBasicParsing -Uri "https://$kv.vault.azure.net/secrets/`$(`$n)?api-version=7.4").value }
    catch { `$v = "<not readable: `$(`$_.Exception.Message)>" }
    '{0}={1}' -f `$n, `$v
}
"@
$tmp = Join-Path ([IO.Path]::GetTempPath()) ("get-labpassword-{0}.ps1" -f [guid]::NewGuid().ToString('N'))
try {
    Set-Content -Path $tmp -Value $remote -Encoding ASCII
    Write-Host "Asking $VmName to read $($names -join ', ') from $kv (about 30-60 seconds)..."
    $msg = az vm run-command invoke -g $ResourceGroup -n $VmName --command-id RunPowerShellScript --scripts "@$tmp" --query "value[0].message" -o tsv
    if ($LASTEXITCODE -ne 0) { throw 'az vm run-command failed (see the error above).' }
}
finally { Remove-Item $tmp -Force -ErrorAction SilentlyContinue }

$found = @($msg -split "`r?`n" | Where-Object { $_ -match '^[a-z-]+-password=' })
if (-not $found) {
    Write-Host $msg
    throw 'The host could not read the vault. Check the private endpoint and DNS (docs/99-troubleshooting.md, "Portal cannot list Key Vault secrets").'
}
$found | ForEach-Object { $k, $v = $_ -split '=', 2; [pscustomobject]@{ Secret = $k; Value = $v } } | Format-Table -AutoSize
