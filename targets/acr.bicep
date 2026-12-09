// OPTIONAL shared target: Azure Container Registry for modernized images (hotel-svc on AKS, loyalty on ACA).
targetScope = 'resourceGroup'

param location string = resourceGroup().location
@maxLength(8)
param namePrefix string = 'mhcat'
param tags object = {}

resource acr 'Microsoft.ContainerRegistry/registries@2023-07-01' = {
  name: toLower('acr${namePrefix}${take(uniqueString(resourceGroup().id), 8)}')
  location: location
  tags: tags
  sku: {
    name: 'Basic'
  }
  properties: {
    adminUserEnabled: false
  }
}

output acrName string = acr.name
output acrLoginServer string = acr.properties.loginServer
