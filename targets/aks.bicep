// OPTIONAL migration target: AKS cluster in landing-zone snet-aks for the modernized hotel-svc (WCF -> CoreWCF / ASP.NET Core).
// Linux system pool only. If you containerize the *unchanged* .NET Framework WCF service you need a Windows node pool:
//   az aks nodepool add -g <rg> --cluster-name <aks> -n win22 --os-type Windows --os-sku Windows2022 --node-count 1
// See docs/09-wcf-to-aks.md.
targetScope = 'resourceGroup'

param location string = resourceGroup().location
@maxLength(8)
param namePrefix string = 'mhcat'

@description('Existing ACR name (from targets/acr.bicep). Leave empty to skip the AcrPull assignment.')
param acrName string = ''

param nodeVmSize string = 'Standard_D4s_v5'
@minValue(1)
@maxValue(5)
param nodeCount int = 2
param tags object = {}

resource lzVnet 'Microsoft.Network/virtualNetworks@2024-05-01' existing = {
  name: 'vnet-lz-${namePrefix}'
}

resource aksSubnet 'Microsoft.Network/virtualNetworks/subnets@2024-05-01' existing = {
  parent: lzVnet
  name: 'snet-aks'
}

resource law 'Microsoft.OperationalInsights/workspaces@2023-09-01' existing = {
  name: 'log-${namePrefix}'
}

resource aks 'Microsoft.ContainerService/managedClusters@2024-05-01' = {
  name: 'aks-${namePrefix}'
  location: location
  tags: tags
  identity: {
    type: 'SystemAssigned'
  }
  sku: {
    name: 'Base'
    tier: 'Free'
  }
  properties: {
    dnsPrefix: 'aks-${namePrefix}'
    enableRBAC: true
    disableLocalAccounts: true
    aadProfile: {
      managed: true
      enableAzureRBAC: true
      tenantID: subscription().tenantId
    }
    oidcIssuerProfile: {
      enabled: true
    }
    securityProfile: {
      workloadIdentity: {
        enabled: true
      }
    }
    agentPoolProfiles: [
      {
        name: 'system'
        mode: 'System'
        count: nodeCount
        vmSize: nodeVmSize
        osType: 'Linux'
        osSKU: 'AzureLinux'
        type: 'VirtualMachineScaleSets'
        vnetSubnetID: aksSubnet.id
      }
    ]
    networkProfile: {
      networkPlugin: 'azure'
      networkPluginMode: 'overlay'
      podCidr: '172.16.0.0/16'
      serviceCidr: '172.17.0.0/16'
      dnsServiceIP: '172.17.0.10'
      loadBalancerSku: 'standard'
    }
    addonProfiles: {
      omsagent: {
        enabled: true
        config: {
          logAnalyticsWorkspaceResourceID: law.id
          useAADAuth: 'true'
        }
      }
    }
  }
}

resource acr 'Microsoft.ContainerRegistry/registries@2023-07-01' existing = if (!empty(acrName)) {
  name: empty(acrName) ? 'placeholder' : acrName
}

// AcrPull for the kubelet identity
resource acrPull 'Microsoft.Authorization/roleAssignments@2022-04-01' = if (!empty(acrName)) {
  name: guid(resourceGroup().id, aks.name, 'acrpull')
  scope: acr
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', '7f951dda-4ed3-4680-a7ca-43fe172d538d')
    principalId: aks.properties.identityProfile.kubeletidentity.objectId
    principalType: 'ServicePrincipal'
  }
}

// Network Contributor on snet-aks so the cluster can create internal load balancers there
resource subnetNetContrib 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(aksSubnet.id, aks.name, 'netcontrib')
  scope: aksSubnet
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', '4d97b98b-1d4f-4787-a291-c67834d212e7')
    principalId: aks.identity.principalId
    principalType: 'ServicePrincipal'
  }
}

output aksName string = aks.name
output oidcIssuerUrl string = aks.properties.oidcIssuerProfile.issuerURL
