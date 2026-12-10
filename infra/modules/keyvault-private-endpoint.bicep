// Private endpoint + private DNS for the lab Key Vault.
// Some subscriptions (for example Microsoft-internal MCAPS subscriptions) enforce an Azure Policy that switches
// Key Vault public network access to Disabled. The Hyper-V host then gets HTTP 403 from the vault. With this
// private endpoint the host reaches the vault over the VNet, whether public access is enabled or not.

@description('Azure region.')
param location string

@description('Short prefix used in resource names.')
param namePrefix string

@description('Name of the existing Key Vault.')
param keyVaultName string

@description('Subnet for the private endpoint.')
param subnetId string

@description('VNets linked to the privatelink.vaultcore.azure.net zone.')
param vnetIds array

@description('Tags applied to all resources.')
param tags object = {}

resource keyVault 'Microsoft.KeyVault/vaults@2023-07-01' existing = {
  name: keyVaultName
}

resource dnsZone 'Microsoft.Network/privateDnsZones@2020-06-01' = {
  name: 'privatelink.vaultcore.azure.net'
  location: 'global'
  tags: tags
}

resource dnsLinks 'Microsoft.Network/privateDnsZones/virtualNetworkLinks@2020-06-01' = [for (vnetId, i) in vnetIds: {
  parent: dnsZone
  name: 'link-${last(split(vnetId, '/'))}'
  location: 'global'
  tags: tags
  properties: {
    registrationEnabled: false
    virtualNetwork: {
      id: vnetId
    }
  }
}]

resource privateEndpoint 'Microsoft.Network/privateEndpoints@2024-05-01' = {
  name: 'pe-kv-${namePrefix}'
  location: location
  tags: tags
  properties: {
    subnet: {
      id: subnetId
    }
    privateLinkServiceConnections: [
      {
        name: 'kv'
        properties: {
          privateLinkServiceId: keyVault.id
          groupIds: [
            'vault'
          ]
        }
      }
    ]
  }
}

resource dnsZoneGroup 'Microsoft.Network/privateEndpoints/privateDnsZoneGroups@2024-05-01' = {
  parent: privateEndpoint
  name: 'default'
  properties: {
    privateDnsZoneConfigs: [
      {
        name: 'vaultcore'
        properties: {
          privateDnsZoneId: dnsZone.id
        }
      }
    ]
  }
  dependsOn: [
    dnsLinks
  ]
}

output privateEndpointId string = privateEndpoint.id
