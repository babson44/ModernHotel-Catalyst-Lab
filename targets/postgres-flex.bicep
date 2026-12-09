// OPTIONAL migration target for hotel-pg: Azure Database for PostgreSQL flexible server (Burstable B1ms, PG 16),
// private endpoint in snet-private-endpoints, private DNS linked to both lab VNets.
// Default: Microsoft Entra authentication only. Set enablePasswordAuth=true (and pass a password) only if your
// migration tool needs a password login (e.g. pg_dump/pg_restore from the nested hotel-pg guest).
// See docs/11-postgres-assessment.md.
targetScope = 'resourceGroup'

param location string = resourceGroup().location
@maxLength(8)
param namePrefix string = 'mhcat'

@description('Entra user/group display name to set as PostgreSQL admin.')
param entraAdminName string

@description('Object ID of that Entra principal.')
param entraAdminObjectId string

@allowed([
  'User'
  'Group'
  'ServicePrincipal'
])
param entraAdminPrincipalType string = 'User'

param enablePasswordAuth bool = false

@description('Only used when enablePasswordAuth = true.')
param administratorLogin string = 'pgadmin'

@secure()
@description('Only used when enablePasswordAuth = true. Read it from Key Vault, never hard-code.')
param administratorLoginPassword string = ''

@allowed([
  '14'
  '15'
  '16'
])
param postgresVersion string = '16'
param tags object = {}

var serverName = toLower('psql-${namePrefix}-${take(uniqueString(resourceGroup().id), 6)}')

resource lzVnet 'Microsoft.Network/virtualNetworks@2024-05-01' existing = {
  name: 'vnet-lz-${namePrefix}'
}

resource onpremVnet 'Microsoft.Network/virtualNetworks@2024-05-01' existing = {
  name: 'vnet-onprem-${namePrefix}'
}

resource pg 'Microsoft.DBforPostgreSQL/flexibleServers@2024-08-01' = {
  name: serverName
  location: location
  tags: tags
  sku: {
    name: 'Standard_B1ms'
    tier: 'Burstable'
  }
  properties: union({
    version: postgresVersion
    storage: {
      storageSizeGB: 32
      autoGrow: 'Enabled'
    }
    backup: {
      backupRetentionDays: 7
      geoRedundantBackup: 'Disabled'
    }
    highAvailability: {
      mode: 'Disabled'
    }
    network: {
      publicNetworkAccess: 'Disabled'
    }
    authConfig: {
      activeDirectoryAuth: 'Enabled'
      passwordAuth: enablePasswordAuth ? 'Enabled' : 'Disabled'
      tenantId: subscription().tenantId
    }
  }, enablePasswordAuth ? {
    administratorLogin: administratorLogin
    administratorLoginPassword: administratorLoginPassword
  } : {})
}

resource pgAdmin 'Microsoft.DBforPostgreSQL/flexibleServers/administrators@2024-08-01' = {
  parent: pg
  name: entraAdminObjectId
  properties: {
    principalName: entraAdminName
    principalType: entraAdminPrincipalType
    tenantId: subscription().tenantId
  }
}

resource loyaltyDb 'Microsoft.DBforPostgreSQL/flexibleServers/databases@2024-08-01' = {
  parent: pg
  name: 'loyalty'
  properties: {
    charset: 'UTF8'
    collation: 'en_US.utf8'
  }
  dependsOn: [
    pgAdmin
  ]
}

resource dnsZone 'Microsoft.Network/privateDnsZones@2024-06-01' = {
  name: 'privatelink.postgres.database.azure.com'
  location: 'global'
  tags: tags
}

resource dnsLinkLz 'Microsoft.Network/privateDnsZones/virtualNetworkLinks@2024-06-01' = {
  parent: dnsZone
  name: 'link-lz'
  location: 'global'
  properties: {
    registrationEnabled: false
    virtualNetwork: {
      id: lzVnet.id
    }
  }
}

resource dnsLinkOnprem 'Microsoft.Network/privateDnsZones/virtualNetworkLinks@2024-06-01' = {
  parent: dnsZone
  name: 'link-onprem'
  location: 'global'
  properties: {
    registrationEnabled: false
    virtualNetwork: {
      id: onpremVnet.id
    }
  }
}

resource pe 'Microsoft.Network/privateEndpoints@2024-05-01' = {
  name: 'pe-${serverName}'
  location: location
  tags: tags
  properties: {
    subnet: {
      id: '${lzVnet.id}/subnets/snet-private-endpoints'
    }
    privateLinkServiceConnections: [
      {
        name: 'postgres'
        properties: {
          privateLinkServiceId: pg.id
          groupIds: [
            'postgresqlServer'
          ]
        }
      }
    ]
  }
}

resource peDns 'Microsoft.Network/privateEndpoints/privateDnsZoneGroups@2024-05-01' = {
  parent: pe
  name: 'default'
  properties: {
    privateDnsZoneConfigs: [
      {
        name: 'postgres'
        properties: {
          privateDnsZoneId: dnsZone.id
        }
      }
    ]
  }
}

output postgresServerName string = pg.name
output postgresFqdn string = pg.properties.fullyQualifiedDomainName
