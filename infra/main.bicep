// ModernHotel Catalyst Lab — main template (resource-group scope).
// Deploys a simulated on-premises hotel datacenter (nested Hyper-V host in Azure) ready to be discovered,
// assessed, planned and migrated with Azure Catalyst (formerly Azure Migrate), plus an empty landing zone.
// Expensive migration targets (SQL MI, AKS, ACA, App Service, PostgreSQL, Azure Files) are NOT deployed here —
// see targets/.
targetScope = 'resourceGroup'

metadata name = 'ModernHotel Catalyst Lab'
metadata description = 'Nested Hyper-V "on-prem" hotel estate for Azure Catalyst + GitHub Copilot modernization labs.'

@description('Azure region (taken from the resource group). Pick one where the preflight says READY: scripts/Test-LabPrerequisites.ps1 -FindRegion.')
param location string = resourceGroup().location

@minLength(3)
@maxLength(8)
@description('Short lowercase prefix used in resource names.')
param namePrefix string = 'mhcat'

@description('Optional azd environment name (tagging only).')
param environmentName string = ''

@description('Admin user name for the host, nested guests and physical server.')
param adminUsername string = 'labadmin'

@secure()
@minLength(12)
@description('Admin password (12+ chars, complex). Stored in Key Vault as lab-admin-password; never written to disk in clear text.')
param adminPassword string

@description('Hyper-V host size (needs nested virtualization). Full lab: 16+ vCPU / 128 GB. v6 sizes automatically use a Gen2 + NVMe image with Standard security. E8*/D16* are the Lite profile (64 GB): the Catalyst appliance then starts with 16 GB. Run scripts/Test-LabPrerequisites.ps1 -FindRegion to see which sizes have capacity and quota for you.')
@allowed([
  'Standard_E16s_v5'
  'Standard_E16as_v5'
  'Standard_E16s_v6'
  'Standard_E16as_v6'
  'Standard_E16ds_v5'
  'Standard_E16ads_v5'
  'Standard_E20s_v5'
  'Standard_E20as_v5'
  'Standard_D32s_v5'
  'Standard_D32as_v5'
  'Standard_D32s_v6'
  'Standard_D32as_v6'
  'Standard_E16s_v4'
  'Standard_E16ds_v4'
  'Standard_E16s_v3'
  'Standard_E20ds_v5'
  'Standard_E32s_v5'
  'Standard_E32ds_v5'
  'Standard_D32ds_v5'
  'Standard_D32ads_v5'
  'Standard_D32s_v4'
  'Standard_D32s_v3'
  'Standard_E8s_v5'
  'Standard_E8as_v5'
  'Standard_E8s_v6'
  'Standard_E8as_v6'
  'Standard_D16s_v5'
  'Standard_D16as_v5'
  'Standard_D16s_v6'
  'Standard_D16as_v6'
])
param hostVmSize string = 'Standard_E16s_v5'

@minValue(512)
@maxValue(4095)
@description('Host data disk size in GB (nested VHDX files, ISO/VHD media, appliance).')
param hostDataDiskSizeGB int = 1024

@description('Enable daily auto-shutdown of the host and physical-server VMs.')
param autoShutdownEnabled bool = true

@description('Auto-shutdown time (HHmm, 24h).')
param autoShutdownTime string = '1900'

@description('Auto-shutdown time zone (Windows time zone ID, e.g. UTC, Pacific Standard Time, W. Europe Standard Time).')
param autoShutdownTimeZone string = 'UTC'

@description('Deploy Azure Bastion (Standard). Required to reach the host unless you have other connectivity.')
param deployBastion bool = true

@description('Deploy the optional "physical" server hotel-legacy-phys (agent-based migration scenario).')
param deployPhysicalServer bool = true

@description('Size of the simulated physical server (Gen1 image, 2 vCPU).')
@allowed([
  'Standard_B2ms'
  'Standard_B2s'
  'Standard_B2s_v2'
  'Standard_B2as_v2'
  'Standard_D2s_v5'
  'Standard_D2as_v5'
  'Standard_D2s_v4'
])
param physicalServerVmSize string = 'Standard_B2ms'

@description('Deploy a Recovery Services vault.')
param deployRecoveryVault bool = true

@description('Peer the on-prem VNet with the landing-zone VNet (simulates hybrid connectivity).')
param peerLandingZone bool = true

@description('GitHub repo (owner/name) whose Releases provide the prebuilt app packages.')
param appReleaseRepo string = 'babson44/ModernHotel-Catalyst-Lab'

@description('Release tag whose assets are installed into the nested guests.')
param appReleaseTag string = 'v0.1.9'

@description('Base URI of the repo content used to fetch scripts (must end with /). Pinned to a release tag by default.')
param _artifactsLocation string = 'https://raw.githubusercontent.com/babson44/ModernHotel-Catalyst-Lab/v0.1.9/'

@secure()
@description('SAS token for _artifactsLocation (leave empty for public GitHub).')
param _artifactsLocationSasToken string = ''

@description('Optional Entra object ID of the lab user; gets Key Vault Secrets User to read lab-admin-password. Leave empty to grant it to whoever runs the deployment.')
param userPrincipalId string = ''

@description('Region for the Azure Catalyst (Migrate) project. Leave empty to use the lab region when supported, otherwise Central US. The project only stores metadata, so it can live in a different region from the VMs.')
param catalystProjectLocation string = ''

// Regions that accept Microsoft.Migrate/migrateProjects (East US, East US 2, West US, West US 3, South Central US ... do not).
var catalystProjectRegions = [
  'centralus', 'westus2', 'canadacentral', 'brazilsouth', 'mexicocentral', 'chilecentral'
  'northeurope', 'westeurope', 'uksouth', 'ukwest', 'francecentral', 'germanywestcentral', 'switzerlandnorth'
  'norwayeast', 'swedencentral', 'polandcentral', 'italynorth', 'spaincentral', 'austriaeast', 'belgiumcentral', 'denmarkeast'
  'eastasia', 'southeastasia', 'japaneast', 'japanwest', 'koreacentral', 'koreasouth', 'centralindia', 'southindia', 'jioindiawest'
  'australiaeast', 'australiasoutheast', 'newzealandnorth', 'indonesiacentral', 'malaysiawest'
  'uaenorth', 'qatarcentral', 'israelcentral', 'southafricanorth'
]
var migrateProjectLocation = !empty(catalystProjectLocation) ? catalystProjectLocation : (contains(catalystProjectRegions, toLower(location)) ? location : 'centralus')

var tags = union({
  workload: 'modernhotel-catalyst-lab'
  'lab-purpose': 'azure-catalyst-migration-demo'
}, empty(environmentName) ? {} : {
  'azd-env-name': environmentName
})

module network 'modules/network.bicep' = {
  name: 'network'
  params: {
    location: location
    namePrefix: namePrefix
    peerLandingZone: peerLandingZone
    tags: tags
  }
}

module platform 'modules/platform.bicep' = {
  name: 'platform'
  params: {
    location: location
    migrateProjectLocation: migrateProjectLocation
    namePrefix: namePrefix
    adminPassword: adminPassword
    userPrincipalId: empty(userPrincipalId) ? deployer().objectId : userPrincipalId
    deployRecoveryVault: deployRecoveryVault
    tags: tags
  }
}

// Private access to Key Vault, so the host bootstrap works even where policy disables public network access.
module keyVaultPrivateEndpoint 'modules/keyvault-private-endpoint.bicep' = {
  name: 'keyvault-private-endpoint'
  params: {
    location: location
    namePrefix: namePrefix
    keyVaultName: platform.outputs.keyVaultName
    subnetId: network.outputs.privateEndpointSubnetId
    vnetIds: [
      network.outputs.onpremVnetId
      network.outputs.lzVnetId
    ]
    tags: tags
  }
}

module bastion 'modules/bastion.bicep' = if (deployBastion) {
  name: 'bastion'
  params: {
    location: location
    namePrefix: namePrefix
    subnetId: network.outputs.bastionSubnetId
    tags: tags
  }
}

module hypervHost 'modules/hyperv-host.bicep' = {
  name: 'hyperv-host'
  params: {
    location: location
    namePrefix: namePrefix
    vmSize: hostVmSize
    adminUsername: adminUsername
    adminPassword: adminPassword
    dataDiskSizeGB: hostDataDiskSizeGB
    subnetId: network.outputs.hostSubnetId
    autoShutdownEnabled: autoShutdownEnabled
    autoShutdownTime: autoShutdownTime
    autoShutdownTimeZone: autoShutdownTimeZone
    tags: tags
  }
}

module hostBootstrap 'modules/host-bootstrap.bicep' = {
  name: 'host-bootstrap'
  params: {
    location: location
    vmName: hypervHost.outputs.vmName
    hostPrincipalId: hypervHost.outputs.principalId
    keyVaultName: platform.outputs.keyVaultName
    adminUsername: adminUsername
    artifactsLocation: _artifactsLocation
    artifactsLocationSasToken: _artifactsLocationSasToken
    appReleaseRepo: appReleaseRepo
    appReleaseTag: appReleaseTag
    tags: tags
  }
  dependsOn: [
    keyVaultPrivateEndpoint
  ]
}

module physicalServer 'modules/physical-server.bicep' = if (deployPhysicalServer) {
  name: 'physical-server'
  params: {
    location: location
    vmSize: physicalServerVmSize
    adminUsername: adminUsername
    adminPassword: adminPassword
    subnetId: network.outputs.physicalSubnetId
    artifactsLocation: _artifactsLocation
    artifactsLocationSasToken: _artifactsLocationSasToken
    appReleaseRepo: appReleaseRepo
    appReleaseTag: appReleaseTag
    autoShutdownEnabled: autoShutdownEnabled
    autoShutdownTime: autoShutdownTime
    autoShutdownTimeZone: autoShutdownTimeZone
    tags: tags
  }
}

output hostVmName string = hypervHost.outputs.vmName
output hostPrivateIp string = hypervHost.outputs.privateIp
output bastionName string = deployBastion ? 'bas-${namePrefix}' : ''
output keyVaultName string = platform.outputs.keyVaultName
@description('Lets azd re-read lab-admin-password from Key Vault on subsequent `azd up` runs.')
output AZURE_KEY_VAULT_NAME string = platform.outputs.keyVaultName
output migrateProjectName string = platform.outputs.migrateProjectName
output recoveryVaultName string = platform.outputs.recoveryVaultName
output logAnalyticsName string = platform.outputs.logAnalyticsName
output onpremVnetName string = network.outputs.onpremVnetName
output landingZoneVnetName string = network.outputs.lzVnetName
output natGatewayPublicIp string = network.outputs.natPublicIp
output physicalServerName string = deployPhysicalServer ? 'hotel-legacy-phys' : ''
output nextSteps string = 'Connect to ${hypervHost.outputs.vmName} with Bastion and open C:\\Lab\\LAB-STATUS.md. Bootstrap takes ~2-3 hours. Then follow docs/02-discover-appliance.md.'
