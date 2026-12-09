// Optional "physical" server for the agent-based migration scenario.
// It is an Azure VM that the lab TREATS as a physical server (discovered via the physical
// appliance/Collector, migrated with the agent-based Mobility service flow). This is a lab
// simulation — see docs/06b-agent-based-physical.md.

@description('Azure region.')
param location string

@description('VM size (small/cheap; e.g. Standard_B2ms or Standard_D2s_v5).')
param vmSize string

@description('Admin user name.')
param adminUsername string

@secure()
@description('Admin password.')
param adminPassword string

@description('Subnet resource ID.')
param subnetId string

@description('Static private IP.')
param privateIp string = '10.10.2.4'

@description('Base URI of the repo content (must end with /).')
param artifactsLocation string

@secure()
@description('SAS token for artifactsLocation (empty for public GitHub).')
param artifactsLocationSasToken string = ''

@description('GitHub repo (owner/name) that publishes the release assets.')
param appReleaseRepo string

@description('Release tag whose assets are installed.')
param appReleaseTag string

@description('Enable daily auto-shutdown.')
param autoShutdownEnabled bool

@description('Auto-shutdown time HHmm.')
param autoShutdownTime string

@description('Auto-shutdown time zone ID.')
param autoShutdownTimeZone string

@description('Tags applied to all resources.')
param tags object = {}

var vmName = 'hotel-legacy-phys'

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
  tags: union(tags, {
    'lab-role': 'simulated-physical-server'
  })
  properties: {
    hardwareProfile: {
      vmSize: vmSize
    }
    osProfile: {
      computerName: 'HOTEL-PHYS01'
      adminUsername: adminUsername
      adminPassword: adminPassword
      windowsConfiguration: {
        enableAutomaticUpdates: true
        provisionVMAgent: true
        timeZone: 'UTC'
      }
    }
    storageProfile: {
      // Gen1 Windows Server 2016 — deliberately "legacy" (end-of-support story).
      imageReference: {
        publisher: 'MicrosoftWindowsServer'
        offer: 'WindowsServer'
        sku: '2016-Datacenter'
        version: 'latest'
      }
      osDisk: {
        name: 'osdisk-${vmName}'
        createOption: 'FromImage'
        caching: 'ReadWrite'
        managedDisk: {
          storageAccountType: 'StandardSSD_LRS'
        }
        deleteOption: 'Delete'
      }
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

resource setup 'Microsoft.Compute/virtualMachines/extensions@2024-07-01' = {
  parent: vm
  name: 'PhysicalServerSetup'
  location: location
  tags: tags
  properties: {
    publisher: 'Microsoft.Compute'
    type: 'CustomScriptExtension'
    typeHandlerVersion: '1.10'
    autoUpgradeMinorVersion: true
    settings: {
      timestamp: 1
    }
    protectedSettings: {
      fileUris: [
        '${uri(artifactsLocation, 'scripts/physical/Initialize-PhysicalServer.ps1')}${artifactsLocationSasToken}'
      ]
      commandToExecute: 'powershell.exe -NoProfile -ExecutionPolicy Bypass -File Initialize-PhysicalServer.ps1 -Mode Register -AppReleaseRepo ${appReleaseRepo} -AppReleaseTag ${appReleaseTag}'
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
output privateIp string = privateIp
