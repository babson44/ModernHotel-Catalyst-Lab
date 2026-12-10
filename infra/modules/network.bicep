// Network for the ModernHotel Catalyst Lab:
//  - "on-prem" VNet (Hyper-V host, simulated physical server, replication appliance, Bastion)
//  - empty landing-zone VNet with subnets for every migration target (deployed later from targets/)
//  - NAT Gateway for outbound internet (no public IPs on VMs)

@description('Azure region.')
param location string

@description('Short prefix used in resource names.')
param namePrefix string

@description('Peer the on-prem VNet with the landing-zone VNet (simulates ExpressRoute/VPN connectivity).')
param peerLandingZone bool = true

@description('Tags applied to all resources.')
param tags object = {}

var onpremVnetName = 'vnet-onprem-${namePrefix}'
var lzVnetName = 'vnet-lz-${namePrefix}'

// ---------------------------------------------------------------------------
// NAT Gateway (outbound internet for host/physical/replication subnets)
// ---------------------------------------------------------------------------
resource natPip 'Microsoft.Network/publicIPAddresses@2024-05-01' = {
  name: 'pip-ng-${namePrefix}'
  location: location
  tags: tags
  sku: {
    name: 'Standard'
  }
  properties: {
    publicIPAllocationMethod: 'Static'
    publicIPAddressVersion: 'IPv4'
  }
}

resource natGateway 'Microsoft.Network/natGateways@2024-05-01' = {
  name: 'ng-${namePrefix}'
  location: location
  tags: tags
  sku: {
    name: 'Standard'
  }
  properties: {
    idleTimeoutInMinutes: 10
    publicIpAddresses: [
      {
        id: natPip.id
      }
    ]
  }
}

// ---------------------------------------------------------------------------
// NSGs — no inbound from Internet. Bastion reaches VMs over the VNet.
// ---------------------------------------------------------------------------
var onpremSecurityRules = [
  {
    name: 'Allow-Bastion-RDP-SSH'
    properties: {
      priority: 100
      direction: 'Inbound'
      access: 'Allow'
      protocol: 'Tcp'
      sourceAddressPrefix: '10.10.250.0/26'
      sourcePortRange: '*'
      destinationAddressPrefix: '*'
      destinationPortRanges: [
        '3389'
        '22'
      ]
    }
  }
  {
    name: 'Allow-Lab-VNets'
    properties: {
      priority: 200
      direction: 'Inbound'
      access: 'Allow'
      protocol: '*'
      sourceAddressPrefixes: [
        '10.10.0.0/16'
        '10.20.0.0/16'
      ]
      sourcePortRange: '*'
      destinationAddressPrefix: '*'
      destinationPortRange: '*'
    }
  }
  {
    name: 'Deny-Internet-Inbound'
    properties: {
      priority: 4000
      direction: 'Inbound'
      access: 'Deny'
      protocol: '*'
      sourceAddressPrefix: 'Internet'
      sourcePortRange: '*'
      destinationAddressPrefix: '*'
      destinationPortRange: '*'
    }
  }
]

resource nsgHost 'Microsoft.Network/networkSecurityGroups@2024-05-01' = {
  name: 'nsg-hyperv-host-${namePrefix}'
  location: location
  tags: tags
  properties: {
    securityRules: onpremSecurityRules
  }
}

resource nsgPhysical 'Microsoft.Network/networkSecurityGroups@2024-05-01' = {
  name: 'nsg-physical-${namePrefix}'
  location: location
  tags: tags
  properties: {
    securityRules: onpremSecurityRules
  }
}

resource nsgReplication 'Microsoft.Network/networkSecurityGroups@2024-05-01' = {
  name: 'nsg-replication-${namePrefix}'
  location: location
  tags: tags
  properties: {
    securityRules: onpremSecurityRules
  }
}

// Landing-zone NSG: allow traffic from both VNets, deny Internet inbound.
resource nsgLz 'Microsoft.Network/networkSecurityGroups@2024-05-01' = {
  name: 'nsg-lz-${namePrefix}'
  location: location
  tags: tags
  properties: {
    securityRules: [
      {
        name: 'Allow-Lab-VNets'
        properties: {
          priority: 100
          direction: 'Inbound'
          access: 'Allow'
          protocol: '*'
          sourceAddressPrefixes: [
            '10.10.0.0/16'
            '10.20.0.0/16'
          ]
          sourcePortRange: '*'
          destinationAddressPrefix: '*'
          destinationPortRange: '*'
        }
      }
      {
        name: 'Deny-Internet-Inbound'
        properties: {
          priority: 4000
          direction: 'Inbound'
          access: 'Deny'
          protocol: '*'
          sourceAddressPrefix: 'Internet'
          sourcePortRange: '*'
          destinationAddressPrefix: '*'
          destinationPortRange: '*'
        }
      }
    ]
  }
}

// SQL MI subnet requires its own NSG + route table (service-aided subnet configuration adds rules).
resource nsgSqlMi 'Microsoft.Network/networkSecurityGroups@2024-05-01' = {
  name: 'nsg-sqlmi-${namePrefix}'
  location: location
  tags: tags
  properties: {
    securityRules: [
      {
        name: 'Allow-Lab-VNets-TDS'
        properties: {
          priority: 1000
          direction: 'Inbound'
          access: 'Allow'
          protocol: 'Tcp'
          sourceAddressPrefixes: [
            '10.10.0.0/16'
            '10.20.0.0/16'
          ]
          sourcePortRange: '*'
          destinationAddressPrefix: '10.20.16.0/24'
          destinationPortRanges: [
            '1433'
            '11000-11999'
          ]
        }
      }
    ]
  }
}

resource rtSqlMi 'Microsoft.Network/routeTables@2024-05-01' = {
  name: 'rt-sqlmi-${namePrefix}'
  location: location
  tags: tags
  properties: {
    disableBgpRoutePropagation: false
  }
}

// ---------------------------------------------------------------------------
// On-prem VNet
// ---------------------------------------------------------------------------
resource onpremVnet 'Microsoft.Network/virtualNetworks@2024-05-01' = {
  name: onpremVnetName
  location: location
  tags: tags
  properties: {
    addressSpace: {
      addressPrefixes: [
        '10.10.0.0/16'
      ]
    }
    subnets: [
      {
        name: 'snet-hyperv-host'
        properties: {
          addressPrefix: '10.10.1.0/24'
          networkSecurityGroup: {
            id: nsgHost.id
          }
          natGateway: {
            id: natGateway.id
          }
        }
      }
      {
        name: 'snet-physical'
        properties: {
          addressPrefix: '10.10.2.0/24'
          networkSecurityGroup: {
            id: nsgPhysical.id
          }
          natGateway: {
            id: natGateway.id
          }
        }
      }
      {
        name: 'snet-replication'
        properties: {
          addressPrefix: '10.10.3.0/24'
          networkSecurityGroup: {
            id: nsgReplication.id
          }
          natGateway: {
            id: natGateway.id
          }
        }
      }
      {
        name: 'snet-private-endpoints'
        properties: {
          addressPrefix: '10.10.10.0/24'
          privateEndpointNetworkPolicies: 'Disabled'
          networkSecurityGroup: {
            id: nsgHost.id
          }
        }
      }
      {
        name: 'AzureBastionSubnet'
        properties: {
          addressPrefix: '10.10.250.0/26'
        }
      }
    ]
  }
}

// ---------------------------------------------------------------------------
// Landing-zone VNet (empty — migration targets land here)
// ---------------------------------------------------------------------------
resource lzVnet 'Microsoft.Network/virtualNetworks@2024-05-01' = {
  name: lzVnetName
  location: location
  tags: tags
  properties: {
    addressSpace: {
      addressPrefixes: [
        '10.20.0.0/16'
      ]
    }
    subnets: [
      {
        name: 'snet-migrated-vms'
        properties: {
          addressPrefix: '10.20.1.0/24'
          networkSecurityGroup: {
            id: nsgLz.id
          }
        }
      }
      {
        name: 'snet-test-migration'
        properties: {
          addressPrefix: '10.20.2.0/24'
          networkSecurityGroup: {
            id: nsgLz.id
          }
        }
      }
      {
        name: 'snet-appsvc-integration'
        properties: {
          addressPrefix: '10.20.3.0/24'
          delegations: [
            {
              name: 'webapp'
              properties: {
                serviceName: 'Microsoft.Web/serverFarms'
              }
            }
          ]
        }
      }
      {
        name: 'snet-aca'
        properties: {
          addressPrefix: '10.20.4.0/23'
          delegations: [
            {
              name: 'aca'
              properties: {
                serviceName: 'Microsoft.App/environments'
              }
            }
          ]
        }
      }
      {
        name: 'snet-aks'
        properties: {
          addressPrefix: '10.20.8.0/22'
          networkSecurityGroup: {
            id: nsgLz.id
          }
        }
      }
      {
        name: 'snet-sqlmi'
        properties: {
          addressPrefix: '10.20.16.0/24'
          networkSecurityGroup: {
            id: nsgSqlMi.id
          }
          routeTable: {
            id: rtSqlMi.id
          }
          delegations: [
            {
              name: 'sqlmi'
              properties: {
                serviceName: 'Microsoft.Sql/managedInstances'
              }
            }
          ]
        }
      }
      {
        name: 'snet-private-endpoints'
        properties: {
          addressPrefix: '10.20.20.0/24'
          privateEndpointNetworkPolicies: 'Disabled'
          networkSecurityGroup: {
            id: nsgLz.id
          }
        }
      }
    ]
  }
}

resource peerOnpremToLz 'Microsoft.Network/virtualNetworks/virtualNetworkPeerings@2024-05-01' = if (peerLandingZone) {
  parent: onpremVnet
  name: 'peer-onprem-to-lz'
  properties: {
    remoteVirtualNetwork: {
      id: lzVnet.id
    }
    allowVirtualNetworkAccess: true
    allowForwardedTraffic: true
  }
}

resource peerLzToOnprem 'Microsoft.Network/virtualNetworks/virtualNetworkPeerings@2024-05-01' = if (peerLandingZone) {
  parent: lzVnet
  name: 'peer-lz-to-onprem'
  properties: {
    remoteVirtualNetwork: {
      id: onpremVnet.id
    }
    allowVirtualNetworkAccess: true
    allowForwardedTraffic: true
  }
  dependsOn: [
    peerOnpremToLz
  ]
}

output onpremVnetId string = onpremVnet.id
output onpremVnetName string = onpremVnet.name
output lzVnetId string = lzVnet.id
output lzVnetName string = lzVnet.name
output hostSubnetId string = '${onpremVnet.id}/subnets/snet-hyperv-host'
output physicalSubnetId string = '${onpremVnet.id}/subnets/snet-physical'
output replicationSubnetId string = '${onpremVnet.id}/subnets/snet-replication'
output bastionSubnetId string = '${onpremVnet.id}/subnets/AzureBastionSubnet'
output privateEndpointSubnetId string = '${onpremVnet.id}/subnets/snet-private-endpoints'
output natPublicIp string = natPip.properties.ipAddress
