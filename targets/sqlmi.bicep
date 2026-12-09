// OPTIONAL migration target: Azure SQL Managed Instance (General Purpose) in the landing-zone snet-sqlmi.
// Entra-only authentication (no SQL admin login/password). Provisioning takes ~30-60+ minutes on first deploy into a subnet.
// Executed path in docs/07-sql-to-sqlmi.md (DMS offline / Catalyst wave).
targetScope = 'resourceGroup'

param location string = resourceGroup().location
@maxLength(8)
param namePrefix string = 'mhcat'

@description('Entra user or group display name / UPN to set as SQL MI admin.')
param entraAdminLogin string

@description('Object ID of that Entra user or group.')
param entraAdminObjectId string

@allowed([
  'User'
  'Group'
  'Application'
])
param entraAdminPrincipalType string = 'User'

@allowed([
  4
  8
  16
])
param vCores int = 4

@minValue(32)
param storageSizeInGB int = 64

@description('Use Azure Hybrid Benefit (BasePrice) if you have SA licenses; LicenseIncluded otherwise.')
@allowed([
  'LicenseIncluded'
  'BasePrice'
])
param licenseType string = 'LicenseIncluded'

param tags object = {}

var miName = toLower('sqlmi-${namePrefix}-${take(uniqueString(resourceGroup().id), 6)}')

resource lzVnet 'Microsoft.Network/virtualNetworks@2024-05-01' existing = {
  name: 'vnet-lz-${namePrefix}'
}

resource sqlmi 'Microsoft.Sql/managedInstances@2023-08-01' = {
  name: miName
  location: location
  tags: tags
  sku: {
    name: 'GP_Gen5'
    tier: 'GeneralPurpose'
    family: 'Gen5'
  }
  identity: {
    type: 'SystemAssigned'
  }
  properties: {
    subnetId: '${lzVnet.id}/subnets/snet-sqlmi'
    licenseType: licenseType
    vCores: vCores
    storageSizeInGB: storageSizeInGB
    publicDataEndpointEnabled: false
    minimalTlsVersion: '1.2'
    zoneRedundant: false
    requestedBackupStorageRedundancy: 'Local'
    administrators: {
      administratorType: 'ActiveDirectory'
      azureADOnlyAuthentication: true
      login: entraAdminLogin
      sid: entraAdminObjectId
      principalType: entraAdminPrincipalType
      tenantId: subscription().tenantId
    }
  }
}

output sqlManagedInstanceName string = sqlmi.name
output sqlManagedInstanceFqdn string = sqlmi.properties.fullyQualifiedDomainName
