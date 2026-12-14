// OPTIONAL migration target for hotel-files: Storage account + Azure file share + Azure Storage Mover (with project).
// Storage Mover migrates the SMB share \\hotel-files\HotelDocs using an agent VM you register on the Hyper-V host
// (see docs/12-files-to-azure-files.md). Shared-key access is enabled by default because SMB clients in a workgroup lab
// cannot use identity-based (AD DS / Entra Kerberos) auth; set allowSharedKeyAccess=false if you configure identity-based access.
targetScope = 'resourceGroup'

param location string = resourceGroup().location
@maxLength(8)
param namePrefix string = 'mhcat'
param allowSharedKeyAccess bool = true
@minValue(100)
param shareQuotaGiB int = 100
param tags object = {}
@description('Region for the Storage Mover resource. Empty = the resource group region if Storage Mover supports it, otherwise eastus2. The storage account always uses `location`.')
param storageMoverLocation string = ''

// Regions where Microsoft.StorageMover is available (from `az provider show -n Microsoft.StorageMover`; extend as new regions appear).
var moverRegions = [
  'eastus'
  'eastus2'
  'westcentralus'
  'westus3'
  'swedencentral'
  'northeurope'
]
var moverLocation = !empty(storageMoverLocation) ? storageMoverLocation : (contains(moverRegions, toLower(location)) ? location : 'eastus2')

var storageName = toLower('st${namePrefix}files${take(uniqueString(resourceGroup().id), 6)}')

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
    allowSharedKeyAccess: allowSharedKeyAccess
    supportsHttpsTrafficOnly: true
    largeFileSharesState: 'Enabled'
  }
}

resource fileService 'Microsoft.Storage/storageAccounts/fileServices@2023-05-01' = {
  parent: storage
  name: 'default'
  properties: {
    shareDeleteRetentionPolicy: {
      enabled: true
      days: 7
    }
  }
}

resource share 'Microsoft.Storage/storageAccounts/fileServices/shares@2023-05-01' = {
  parent: fileService
  name: 'hoteldocs'
  properties: {
    shareQuota: shareQuotaGiB
    enabledProtocols: 'SMB'
    accessTier: 'TransactionOptimized'
  }
}

resource mover 'Microsoft.StorageMover/storageMovers@2024-07-01' = {
  name: 'smover-${namePrefix}'
  location: moverLocation
  tags: tags
  properties: {
    description: 'ModernHotel lab: hotel-files SMB share to Azure Files'
  }
}

resource moverProject 'Microsoft.StorageMover/storageMovers/projects@2024-07-01' = {
  parent: mover
  name: 'hotel-files'
  properties: {
    description: 'Migrate \\\\hotel-files\\HotelDocs to Azure Files share hoteldocs'
  }
}

output storageAccountName string = storage.name
output fileShareName string = share.name
output storageMoverName string = mover.name
output storageMoverId string = mover.id
output storageMoverLocation string = mover.location
output storageAccountId string = storage.id
