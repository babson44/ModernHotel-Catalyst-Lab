// Hyper-V host VM ("on-premises datacenter"). Nested virtualization requires Security type Standard
// (not Trusted Launch). A Gen1 Marketplace image is used so Trusted-Launch-by-default can never apply.

@description('Azure region.')
param location string

@description('Short prefix used in resource names.')
param namePrefix string

@description('Host VM size. Must support nested virtualization (Dv5/Dsv5/Ev5/Esv5/Dv6/Ev6 families).')
param vmSize string

@description('Admin user name.')
param adminUsername string

@secure()
@description('Admin password.')
param adminPassword string

@description('Size of the data disk that stores nested VHDX files and media (GB).')
param dataDiskSizeGB int

@description('Subnet resource ID for the host NIC.')
param subnetId string

@description('Static private IP of the host.')
param privateIp string = '10.10.1.4'

@description('Enable daily auto-shutdown.')
param autoShutdownEnabled bool

@description('Auto-shutdown time HHmm.')
param autoShutdownTime string

@description('Auto-shutdown time zone ID (Windows time zone name, e.g. UTC, Pacific Standard Time).')
param autoShutdownTimeZone string

@description('Tags applied to all resources.')
param tags object = {}

var vmName = 'vm-${namePrefix}-hv'

resource nic 'Microsoft.Network/networkInterfaces@2024-05-01' = {
  name: 'nic-${vmName}'
  location: location
  tags: tags
  properties: {
    enableAcceleratedNetworking: true
    ipConfigurations: [
      {
        name: 'ipconfig1'
        properties: {
          privateIPAllocationMethod: 'Static'
          privateIPAddress: privateIp
          subnet: {
            id: subnetId
          }
        }
      }
    ]
  }
}

resource vm 'Microsoft.Compute/virtualMachines@2024-07-01' = {
  name: vmName
  location: location
  tags: tags
  identity: {
    type: 'SystemAssigned'
  }
  properties: {
    hardwareProfile: {
      vmSize: vmSize
    }
    osProfile: {
      computerName: 'HV-HOST01'
      adminUsername: adminUsername
      adminPassword: adminPassword
      windowsConfiguration: {
        enableAutomaticUpdates: true
        provisionVMAgent: true
        timeZone: 'UTC'
        patchSettings: {
          patchMode: 'AutomaticByOS'
        }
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
        caching: 'ReadWrite'
        diskSizeGB: 256
        managedDisk: {
          storageAccountType: 'Premium_LRS'
        }
        deleteOption: 'Delete'
      }
      dataDisks: [
        {
          name: 'datadisk-${vmName}'
          lun: 0
          createOption: 'Empty'
          diskSizeGB: dataDiskSizeGB
          caching: 'None'
          managedDisk: {
            storageAccountType: 'Premium_LRS'
          }
          deleteOption: 'Delete'
        }
      ]
    }
    networkProfile: {
      networkInterfaces: [
        {
          id: nic.id
          properties: {
            deleteOption: 'Delete'
          }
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

resource autoShutdown 'Microsoft.DevTestLab/schedules@2018-09-15' = if (autoShutdownEnabled) {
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

output vmName string = vm.name
output vmId string = vm.id
output principalId string = vm.identity.principalId
output privateIp string = privateIp
