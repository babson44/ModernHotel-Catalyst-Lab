// OPTIONAL: Azure Catalyst replication appliance VM for the AGENT-BASED physical-server scenario
// (docs/06b-agent-based-physical.md). Placed in the "on-prem" VNet snet-replication (10.10.3.0/24) so it can reach
// hotel-legacy-phys (10.10.2.4) over 443/9443 like a real on-premises replication appliance.
// Sizing follows the Learn replication-appliance requirements (8 vCPU, 16 GB RAM, 600 GB cache/retention disk);
// verify against https://learn.microsoft.com/azure/migrate/migrate-replication-appliance before deploying.
// The appliance software itself is installed manually (download from the Catalyst project) — see the guide.
// Deploy with the password from Key Vault, e.g.
//   az deployment group create -g <rg> -f targets/replication-appliance.bicep \
//     -p adminPassword="$(az keyvault secret show --vault-name <kv> -n lab-admin-password --query value -o tsv)"
targetScope = 'resourceGroup'

param location string = resourceGroup().location
@maxLength(8)
param namePrefix string = 'mhcat'
param adminUsername string = 'labadmin'

@secure()
param adminPassword string

@allowed([
  'Standard_D8s_v5'
  'Standard_D8as_v5'
  'Standard_F8s_v2'
])
param vmSize string = 'Standard_D8s_v5'

param privateIp string = '10.10.3.4'
param autoShutdownEnabled bool = true
param autoShutdownTime string = '1900'
param autoShutdownTimeZone string = 'UTC'
param tags object = {}

var vmName = 'vm-${namePrefix}-repl'

resource onpremVnet 'Microsoft.Network/virtualNetworks@2024-05-01' existing = {
  name: 'vnet-onprem-${namePrefix}'
}

resource nic 'Microsoft.Network/networkInterfaces@2024-05-01' = {
  name: 'nic-${vmName}'
  location: location
  tags: tags
  properties: {
    ipConfigurations: [
      {
        name: 'ipconfig1'
        properties: {
          privateIPAllocationMethod: 'Static'
          privateIPAddress: privateIp
          subnet: {
            id: '${onpremVnet.id}/subnets/snet-replication'
          }
        }
      }
    ]
  }
}

// Gen1 image + API 2024-07-01 => Security type Standard (no Trusted Launch defaulting).
resource vm 'Microsoft.Compute/virtualMachines@2024-07-01' = {
  name: vmName
  location: location
  tags: union(tags, {
    'lab-role': 'replication-appliance'
  })
  properties: {
    hardwareProfile: {
      vmSize: vmSize
    }
    osProfile: {
      computerName: 'REPL-APPL01'
      adminUsername: adminUsername
      adminPassword: adminPassword
      windowsConfiguration: {
        provisionVMAgent: true
        enableAutomaticUpdates: true
      }
    }
    storageProfile: {
      imageReference: {
        publisher: 'MicrosoftWindowsServer'
        offer: 'WindowsServer'
        sku: '2022-datacenter'
        version: 'latest'
      }
      osDisk: {
        name: 'osdisk-${vmName}'
        createOption: 'FromImage'
        diskSizeGB: 128
        managedDisk: {
          storageAccountType: 'Premium_LRS'
        }
      }
      dataDisks: [
        {
          name: 'data-${vmName}-cache'
          lun: 0
          createOption: 'Empty'
          diskSizeGB: 620
          caching: 'None'
          managedDisk: {
            storageAccountType: 'StandardSSD_LRS'
          }
        }
      ]
    }
    networkProfile: {
      networkInterfaces: [
        {
          id: nic.id
        }
      ]
    }
    diagnosticsProfile: {
      bootDiagnostics: {
        enabled: true
      }
    }
  }
}

resource shutdown 'Microsoft.DevTestLab/schedules@2018-09-15' = if (autoShutdownEnabled) {
  name: 'shutdown-computevm-${vmName}'
  location: location
  tags: tags
  properties: {
    status: 'Enabled'
    taskType: 'ComputeVmShutdownTask'
    dailyRecurrence: {
      time: autoShutdownTime
    }
    timeZoneId: autoShutdownTimeZone
    targetResourceId: vm.id
    notificationSettings: {
      status: 'Disabled'
    }
  }
}

output replicationApplianceVmName string = vm.name
output replicationAppliancePrivateIp string = privateIp
