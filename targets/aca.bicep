// OPTIONAL migration target: Azure Container Apps environment (workload profiles, VNet-integrated into snet-aca)
// plus a user-assigned identity with AcrPull, for the upgraded loyalty service (Java 21 / Spring Boot 3).
// The container app itself is created in docs/10-java-to-aca.md once the image exists in ACR.
targetScope = 'resourceGroup'

param location string = resourceGroup().location
@maxLength(8)
param namePrefix string = 'mhcat'

@description('Existing ACR name (from targets/acr.bicep). Leave empty to skip the AcrPull assignment.')
param acrName string = ''

@description('Internal-only environment (no public ingress).')
param internalOnly bool = false
param tags object = {}

resource lzVnet 'Microsoft.Network/virtualNetworks@2024-05-01' existing = {
  name: 'vnet-lz-${namePrefix}'
}

resource law 'Microsoft.OperationalInsights/workspaces@2023-09-01' existing = {
  name: 'log-${namePrefix}'
}

resource appIdentity 'Microsoft.ManagedIdentity/userAssignedIdentities@2023-01-31' = {
  name: 'id-${namePrefix}-loyalty'
  location: location
  tags: tags
}

resource env 'Microsoft.App/managedEnvironments@2024-03-01' = {
  name: 'cae-${namePrefix}'
  location: location
  tags: tags
  properties: {
    vnetConfiguration: {
      infrastructureSubnetId: '${lzVnet.id}/subnets/snet-aca'
      internal: internalOnly
    }
    workloadProfiles: [
      {
        name: 'Consumption'
        workloadProfileType: 'Consumption'
      }
    ]
    appLogsConfiguration: {
      destination: 'log-analytics'
      logAnalyticsConfiguration: {
        customerId: law.properties.customerId
        sharedKey: law.listKeys().primarySharedKey
      }
    }
  }
}

resource acr 'Microsoft.ContainerRegistry/registries@2023-07-01' existing = if (!empty(acrName)) {
  name: empty(acrName) ? 'placeholder' : acrName
}

resource acrPull 'Microsoft.Authorization/roleAssignments@2022-04-01' = if (!empty(acrName)) {
  name: guid(resourceGroup().id, appIdentity.id, 'acrpull')
  scope: acr
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', '7f951dda-4ed3-4680-a7ca-43fe172d538d')
    principalId: appIdentity.properties.principalId
    principalType: 'ServicePrincipal'
  }
}

output environmentName string = env.name
output environmentDefaultDomain string = env.properties.defaultDomain
output identityId string = appIdentity.id
output identityClientId string = appIdentity.properties.clientId
