// OPTIONAL Key Vault for migration credentials (used by Catalyst wave execution parameters and docs 05b/11/12).
// The lab Key Vault (kv-<prefix>-...) has public network access disabled, so the Azure portal and Catalyst cannot
// read secrets from it. This small RBAC-only vault holds just the credentials a migration step needs, e.g. the SMB
// password for \\hotel-files\HotelDocs (Storage Mover source endpoint) or the PostgreSQL target admin password.
// scripts/Deploy-WaveTargets.ps1 deploys it and grants you Key Vault Secrets Officer.
targetScope = 'resourceGroup'

param location string = resourceGroup().location
@maxLength(8)
param namePrefix string = 'mhcat'
param tags object = {}

@description('Secrets to store, as { "secret-name": "value" }. Existing secrets with other names are left untouched.')
@secure()
param secrets object = {}

@description('Optional object IDs (users or service principals) to grant Key Vault Secrets User, e.g. the Catalyst project managed identity.')
param secretReaderPrincipalIds array = []

@description('Optional object IDs to grant Key Vault Secrets Officer (read and manage secrets), e.g. you.')
param secretOfficerPrincipalIds array = []

var vaultName = toLower('kv${namePrefix}mig${take(uniqueString(resourceGroup().id), 8)}')
var secretsUserRoleId = '4633458b-17de-408a-b874-0445c86b69e6'
var secretsOfficerRoleId = 'b86a8fe4-44ce-4948-aee5-eccb2c155cd7'

resource vault 'Microsoft.KeyVault/vaults@2023-07-01' = {
  name: vaultName
  location: location
  tags: tags
  properties: {
    tenantId: tenant().tenantId
    sku: {
      family: 'A'
      name: 'standard'
    }
    enableRbacAuthorization: true
    enableSoftDelete: true
    softDeleteRetentionInDays: 7
    publicNetworkAccess: 'Enabled'
  }
}

resource secretItems 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = [for s in items(secrets): {
  parent: vault
  name: s.key
  properties: {
    value: s.value
  }
}]

resource readers 'Microsoft.Authorization/roleAssignments@2022-04-01' = [for p in secretReaderPrincipalIds: {
  scope: vault
  name: guid(vault.id, p, secretsUserRoleId)
  properties: {
    principalId: p
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', secretsUserRoleId)
  }
}]

resource officers 'Microsoft.Authorization/roleAssignments@2022-04-01' = [for p in secretOfficerPrincipalIds: {
  scope: vault
  name: guid(vault.id, p, secretsOfficerRoleId)
  properties: {
    principalId: p
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', secretsOfficerRoleId)
  }
}]

output vaultName string = vault.name
output vaultId string = vault.id
output vaultUri string = vault.properties.vaultUri
