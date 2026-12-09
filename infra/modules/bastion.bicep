// Azure Bastion (Standard, native client / tunneling) — the only way into the lab. No public IPs on VMs.

@description('Azure region.')
param location string

@description('Short prefix used in resource names.')
param namePrefix string

@description('AzureBastionSubnet resource ID.')
param subnetId string

@description('Tags applied to all resources.')
param tags object = {}

resource pip 'Microsoft.Network/publicIPAddresses@2024-05-01' = {
  name: 'pip-bas-${namePrefix}'
  location: location
  tags: tags
  sku: {
    name: 'Standard'
  }
  properties: {
    publicIPAllocationMethod: 'Static'
  }
}

resource bastion 'Microsoft.Network/bastionHosts@2024-05-01' = {
  name: 'bas-${namePrefix}'
  location: location
  tags: tags
  sku: {
    name: 'Standard'
  }
  properties: {
    enableTunneling: true
    enableFileCopy: true
    ipConfigurations: [
      {
        name: 'ipconfig1'
        properties: {
          subnet: {
            id: subnetId
          }
          publicIPAddress: {
            id: pip.id
          }
        }
      }
    ]
  }
}

output bastionName string = bastion.name
