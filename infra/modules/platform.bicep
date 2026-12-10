// Shared platform resources: Key Vault (RBAC), Log Analytics, Azure Catalyst (Azure Migrate) project,
// Recovery Services vault.

@description('Azure region.')
param location string

@description('Region for the Azure Catalyst (Migrate) project. It is metadata only and may differ from the lab region.')
param migrateProjectLocation string = location

@description('Short prefix used in resource names.')
param namePrefix string

@secure()
@description('Lab admin password, stored as Key Vault secret lab-admin-password.')
param adminPassword string

@description('Optional Entra object ID of the user running the lab. Gets Key Vault Secrets User so they can read lab-admin-password.')
param userPrincipalId string = ''

@description('Deploy a Recovery Services vault (used by Hyper-V replication / backup scenarios).')
param deployRecoveryVault bool = true

@description('Tags applied to all resources.')
param tags object = {}

var uniq = take(uniqueString(resourceGroup().id, namePrefix), 10)
var keyVaultName = 'kv-${namePrefix}-${uniq}'
var keyVaultSecretsUserRoleId = '4633458b-17de-408a-b874-0445c86b69e6'

resource logAnalytics 'Microsoft.OperationalInsights/workspaces@2023-09-01' = {
  name: 'log-${namePrefix}'
  location: location
  tags: tags
  properties: {
    sku: {
      name: 'PerGB2018'
    }
    retentionInDays: 30
  }
}

resource keyVault 'Microsoft.KeyVault/vaults@2023-07-01' = {
  name: keyVaultName
  location: location
  tags: tags
  properties: {
    tenantId: subscription().tenantId
    sku: {
      family: 'A'
      name: 'standard'
    }
    enableRbacAuthorization: true
    enableSoftDelete: true
    softDeleteRetentionInDays: 7
    publicNetworkAccess: 'Enabled'
    networkAcls: {
      defaultAction: 'Allow'
      bypass: 'AzureServices'
    }
  }
}

resource adminPasswordSecret 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = {
  parent: keyVault
  name: 'lab-admin-password'
  properties: {
    value: adminPassword
    contentType: 'Lab admin password (labadmin on host, guests and physical server)'
  }
}

resource userSecretsReader 'Microsoft.Authorization/roleAssignments@2022-04-01' = if (!empty(userPrincipalId)) {
  name: guid(keyVault.id, userPrincipalId, keyVaultSecretsUserRoleId)
  scope: keyVault
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', keyVaultSecretsUserRoleId)
    principalId: userPrincipalId
  }
}

resource kvDiagnostics 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = {
  name: 'to-log-analytics'
  scope: keyVault
  properties: {
    workspaceId: logAnalytics.id
    logs: [
      {
        categoryGroup: 'audit'
        enabled: true
      }
    ]
  }
}

// Azure Catalyst (formerly Azure Migrate) project. The resource provider/type names are unchanged.
// You can also create a fresh project in the portal (required for the Collector import path).
resource migrateProject 'Microsoft.Migrate/migrateProjects@2020-05-01' = {
  name: 'migr-${namePrefix}'
  location: migrateProjectLocation
  tags: union(tags, {
    'Migrate Project': 'migr-${namePrefix}'
  })
  properties: {
    publicNetworkAccess: 'Enabled'
  }
}

// A portal-created project registers these three solutions. Without them the portal's
// Discover > "Generate key" step spins forever (see Azure quickstart migrate-project-create).
var migrateSolutions = [
  { name: 'Servers-Assessment-ServerAssessment', tool: 'ServerAssessment', purpose: 'Assessment', status: 'Active' }
  { name: 'Servers-Discovery-ServerDiscovery', tool: 'ServerDiscovery', purpose: 'Discovery', status: 'Inactive' }
  { name: 'Servers-Migration-ServerMigration', tool: 'ServerMigration', purpose: 'Migration', status: 'Active' }
]

@batchSize(1)
resource migrateProjectSolutions 'Microsoft.Migrate/migrateProjects/solutions@2020-05-01' = [for s in migrateSolutions: {
  parent: migrateProject
  name: s.name
  properties: {
    tool: s.tool
    purpose: s.purpose
    goal: 'Servers'
    status: s.status
  }
}]

resource recoveryVault 'Microsoft.RecoveryServices/vaults@2024-04-01' = if (deployRecoveryVault) {
  name: 'rsv-${namePrefix}'
  location: location
  tags: tags
  sku: {
    name: 'RS0'
    tier: 'Standard'
  }
  properties: {
    publicNetworkAccess: 'Enabled'
  }
}

output keyVaultName string = keyVault.name
output keyVaultId string = keyVault.id
output keyVaultUri string = keyVault.properties.vaultUri
output logAnalyticsId string = logAnalytics.id
output logAnalyticsName string = logAnalytics.name
output migrateProjectName string = migrateProject.name
output migrateProjectId string = migrateProject.id
output recoveryVaultName string = deployRecoveryVault ? 'rsv-${namePrefix}' : ''
