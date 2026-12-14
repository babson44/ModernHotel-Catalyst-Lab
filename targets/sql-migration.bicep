// OPTIONAL migration prerequisites for hotel-sql -> SQL Managed Instance (wave "Core booking", docs/07-sql-to-sqlmi.md):
// a storage account with the `hoteldb-backups` blob container for the offline backup/restore migration, and an
// Azure Database Migration Service (DMS) instance. With backups in Azure Blob storage DMS needs no self-hosted
// integration runtime. The SQL MI itself comes from targets/sqlmi.bicep.
targetScope = 'resourceGroup'

param location string = resourceGroup().location
@maxLength(8)
param namePrefix string = 'mhcat'
param tags object = {}

var storageName = toLower('st${namePrefix}bak${take(uniqueString(resourceGroup().id), 6)}')

resource storage 'Microsoft.Storage/storageAccounts@2023-05-01' = {
  name: storageName
  location: location
  tags: tags
  kind: 'StorageV2'
  sku: {
    name: 'Standard_LRS'
  }
  properties: {
    minimumTlsVersion: 'TLS1_2'
    allowBlobPublicAccess: false
    supportsHttpsTrafficOnly: true
    accessTier: 'Hot'
  }
}

resource blobService 'Microsoft.Storage/storageAccounts/blobServices@2023-05-01' = {
  parent: storage
  name: 'default'
}

resource container 'Microsoft.Storage/storageAccounts/blobServices/containers@2023-05-01' = {
  parent: blobService
  name: 'hoteldb-backups'
  properties: {
    publicAccess: 'None'
  }
}

resource dms 'Microsoft.DataMigration/sqlMigrationServices@2022-03-30-preview' = {
  name: 'dms-${namePrefix}'
  location: location
  tags: tags
  properties: {}
}

output backupStorageAccountName string = storage.name
output backupStorageAccountId string = storage.id
output backupContainerName string = container.name
output dmsName string = dms.name
output dmsId string = dms.id
