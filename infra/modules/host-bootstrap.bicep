// Grants the Hyper-V host's managed identity access to Key Vault and runs the bootstrap
// (Custom Script Extension). The CSE only stages scripts and registers a SYSTEM scheduled task
// (ModernHotelLabBootstrap) that drives the resumable, reboot-safe build of the nested estate.

@description('Azure region.')
param location string

@description('Host VM name.')
param vmName string

@description('Host managed identity principal ID.')
param hostPrincipalId string

@description('Key Vault name.')
param keyVaultName string

@description('Admin user name used on nested guests.')
param adminUsername string

@description('Base URI of the repo content (must end with /), e.g. https://raw.githubusercontent.com/<owner>/<repo>/<tag>/')
param artifactsLocation string

@secure()
@description('SAS token for artifactsLocation (empty for public GitHub).')
param artifactsLocationSasToken string = ''

@description('GitHub repo (owner/name) that publishes the release assets.')
param appReleaseRepo string

@description('Release tag whose assets are installed into the guests.')
param appReleaseTag string

@description('Tags applied to all resources.')
param tags object = {}

var keyVaultSecretsOfficerRoleId = 'b86a8fe4-44ce-4948-aee5-eccb2c155cd7'

var scriptFiles = [
  'scripts/host/Initialize-LabHost.ps1'
  'scripts/host/LabCommon.psm1'
  'scripts/host/LabManifest.psd1'
  'scripts/host/New-StorageMoverAgent.ps1'
  'scripts/guests/windows/Initialize-Guest.ps1'
  'scripts/guests/windows/Install-HotelWeb.ps1'
  'scripts/guests/windows/Install-HotelSvc.ps1'
  'scripts/guests/windows/Install-HotelSql.ps1'
  'scripts/guests/windows/Install-HotelFiles.ps1'
  'scripts/guests/linux/init-linux-guest.sh'
  'scripts/guests/linux/install-hotel-java.sh'
  'scripts/guests/linux/install-hotel-pg.sh'
  'scripts/Get-LabStatus.ps1'
  'scripts/Register-ReplicationProvider.ps1'
  'scripts/Install-Collector.ps1'
  'scripts/Start-Lab.ps1'
  'scripts/Stop-Lab.ps1'
  'scripts/Start-HotelTraffic.ps1'
]

resource keyVault 'Microsoft.KeyVault/vaults@2023-07-01' existing = {
  name: keyVaultName
}

resource hostVm 'Microsoft.Compute/virtualMachines@2024-07-01' existing = {
  name: vmName
}

// Officer (read + write): the host reads lab-admin-password and writes generated app DB passwords.
resource hostKvOfficer 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(keyVault.id, hostPrincipalId, keyVaultSecretsOfficerRoleId)
  scope: keyVault
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', keyVaultSecretsOfficerRoleId)
    principalId: hostPrincipalId
    principalType: 'ServicePrincipal'
  }
}

resource bootstrap 'Microsoft.Compute/virtualMachines/extensions@2024-07-01' = {
  parent: hostVm
  name: 'LabBootstrap'
  location: location
  tags: tags
  properties: {
    publisher: 'Microsoft.Compute'
    type: 'CustomScriptExtension'
    typeHandlerVersion: '1.10'
    autoUpgradeMinorVersion: true
    settings: {
      timestamp: 1
    }
    protectedSettings: {
      fileUris: [for f in scriptFiles: '${uri(artifactsLocation, f)}${artifactsLocationSasToken}']
      commandToExecute: 'powershell.exe -NoProfile -ExecutionPolicy Bypass -File Initialize-LabHost.ps1 -Mode Register -KeyVaultName ${keyVaultName} -AdminUsername ${adminUsername} -AppReleaseRepo ${appReleaseRepo} -AppReleaseTag ${appReleaseTag}'
    }
  }
  dependsOn: [
    hostKvOfficer
  ]
}

output bootstrapExtensionName string = bootstrap.name
