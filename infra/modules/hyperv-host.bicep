// Hyper-V host VM ("on-premises datacenter"). Nested virtualization requires Security type Standard (not Trusted Launch).
// v3/v4/v5 sizes use a Gen1 image (Trusted Launch can never apply). v6 sizes are Gen2 + NVMe only, so they get the
// Gen2 image, an NVMe disk controller and an explicit securityType Standard (API 2025-11-01+) to bypass Trusted-Launch-by-default.

@description('Azure region.')
param location string

@description('Short prefix used in resource names.')
param namePrefix string

@description('Host VM size. Must support nested virtualization (Dsv3-v6 / Esv3-v6 families, Intel or AMD).')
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
var isGen2NvmeOnly = contains(toLower(vmSize), '_v6')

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

resource vm 'Microsoft.Compute/virtualMachines@2025-11-01' = {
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
      diskControllerType: isGen2NvmeOnly ? 'NVMe' : null
      imageReference: {
        publisher: 'MicrosoftWindowsServer'
        offer: 'WindowsServer'
        sku: isGen2NvmeOnly ? '2022-datacenter-g2' : '2022-datacenter'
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
    securityProfile: isGen2NvmeOnly ? {
      securityType: 'Standard'
    } : null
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
