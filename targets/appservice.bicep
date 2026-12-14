// OPTIONAL migration target for hotel-web: App Service (Windows) — either a standard Premium v3 plan
// (Catalyst web-app migration / upgraded .NET app) or a Managed Instance on Azure App Service plan (Pv4, isCustomMode),
// which keeps OS-level customization for the unchanged .NET Framework app. Managed Instance is GA in select regions
// per Microsoft Learn (2026); check region availability before deploying. See docs/08-dotnet-to-appservice-copilot.md.
targetScope = 'resourceGroup'

param location string = resourceGroup().location
@maxLength(8)
param namePrefix string = 'mhcat'

@allowed([
  'Standard'
  'ManagedInstance'
])
param planMode string = 'Standard'

@description('Runtime stack for the web app in Standard mode: v4.0 = .NET Framework 4.8, v8.0 = .NET 8.')
@allowed([
  'v4.0'
  'v8.0'
  'v10.0'
])
param netFrameworkVersion string = 'v4.0'
param tags object = {}

var isMi = planMode == 'ManagedInstance'
var suffix = take(uniqueString(resourceGroup().id), 6)

resource lzVnet 'Microsoft.Network/virtualNetworks@2024-05-01' existing = {
  name: 'vnet-lz-${namePrefix}'
}

resource law 'Microsoft.OperationalInsights/workspaces@2023-09-01' existing = {
  name: 'log-${namePrefix}'
}

resource appInsights 'Microsoft.Insights/components@2020-02-02' = {
  name: 'appi-${namePrefix}-web'
  location: location
  tags: tags
  kind: 'web'
  properties: {
    Application_Type: 'web'
    WorkspaceResourceId: law.id
    DisableLocalAuth: true
  }
}

resource planIdentity 'Microsoft.ManagedIdentity/userAssignedIdentities@2023-01-31' = if (isMi) {
  name: 'id-${namePrefix}-asp-mi'
  location: location
  tags: tags
}

resource plan 'Microsoft.Web/serverfarms@2025-03-01' = {
  name: 'asp-${namePrefix}-${toLower(planMode)}'
  location: location
  tags: tags
  kind: 'windows'
  sku: isMi ? {
    name: 'P1v4'
    tier: 'PremiumV4'
    capacity: 1
  } : {
    name: 'P0v3'
    tier: 'PremiumV3'
    capacity: 1
  }
  identity: isMi ? {
    type: 'UserAssigned'
    userAssignedIdentities: {
      '${planIdentity.id}': {}
    }
  } : null
  properties: isMi ? {
    isCustomMode: true
    reserved: false
    planDefaultIdentity: {
      identityType: 'UserAssigned'
      userAssignedIdentityResourceId: planIdentity.id
    }
  } : {
    reserved: false
  }
}

resource site 'Microsoft.Web/sites@2024-04-01' = {
  name: 'app-${namePrefix}-web-${suffix}'
  location: location
  tags: tags
  kind: 'app'
  identity: {
    type: 'SystemAssigned'
  }
  properties: {
    serverFarmId: plan.id
    httpsOnly: true
    virtualNetworkSubnetId: isMi ? null : '${lzVnet.id}/subnets/snet-appsvc-integration'
    siteConfig: {
      netFrameworkVersion: netFrameworkVersion
      minTlsVersion: '1.2'
      ftpsState: 'Disabled'
      alwaysOn: true
      vnetRouteAllEnabled: !isMi
      appSettings: [
        {
          name: 'APPLICATIONINSIGHTS_CONNECTION_STRING'
          value: appInsights.properties.ConnectionString
        }
        {
          name: 'HotelName'
          value: 'Grand Azure Hotel'
        }
      ]
    }
  }
}

resource basicPublishingFtp 'Microsoft.Web/sites/basicPublishingCredentialsPolicies@2024-04-01' = {
  parent: site
  name: 'ftp'
  properties: {
    allow: false
  }
}

resource basicPublishingScm 'Microsoft.Web/sites/basicPublishingCredentialsPolicies@2024-04-01' = {
  parent: site
  name: 'scm'
  properties: {
    allow: false
  }
}

output webAppName string = site.name
output webAppUrl string = 'https://${site.properties.defaultHostName}'
output webAppPrincipalId string = site.identity.principalId
output planName string = plan.name
