// =============================================================================
// Hub-Spoke Network Topology Module
// =============================================================================
// Enterprise networking with Azure Firewall, Bastion, Private DNS Zones,
// and hub-spoke architecture following Azure Landing Zone patterns
// =============================================================================

@description('Azure region for resources')
param location string

@description('Environment name')
param environment string

@description('Naming prefix for resources')
param namingPrefix string

@description('Enable zone redundancy')
param enableZoneRedundancy bool

@description('Enable private endpoints')
param enablePrivateEndpoints bool

@description('Resource tags')
param tags object

// -----------------------------------------------------------------------------
// Variables
// -----------------------------------------------------------------------------

var hubVnetName = 'vnet-${namingPrefix}-hub-${location}'
var spokeMonitoringVnetName = 'vnet-${namingPrefix}-spoke-monitoring-${location}'
var spokeComputeVnetName = 'vnet-${namingPrefix}-spoke-compute-${location}'
var firewallName = 'afw-${namingPrefix}-${location}'
var firewallPolicyName = 'afwp-${namingPrefix}-${location}'
var bastionName = 'bas-${namingPrefix}-${location}'
var routeTableName = 'rt-${namingPrefix}-default'
var nsgName = 'nsg-${namingPrefix}-default'

// Address spaces
var hubAddressPrefix = '10.0.0.0/16'
var spokeMonitoringAddressPrefix = '10.1.0.0/16'
var spokeComputeAddressPrefix = '10.2.0.0/16'

// Hub subnets
var hubSubnets = {
  firewall: '10.0.0.0/26'
  firewallManagement: '10.0.0.64/26'
  bastion: '10.0.1.0/26'
  gateway: '10.0.2.0/27'
  privateEndpoints: '10.0.3.0/24'
  management: '10.0.4.0/24'
}

// Spoke monitoring subnets
var monitoringSubnets = {
  logAnalytics: '10.1.0.0/24'
  automation: '10.1.1.0/24'
  functions: '10.1.2.0/24'
}

// Spoke compute subnets
var computeSubnets = {
  vms: '10.2.0.0/22'
  aks: '10.2.4.0/22'
  containers: '10.2.8.0/24'
}

// -----------------------------------------------------------------------------
// Network Security Group - Default
// -----------------------------------------------------------------------------

resource defaultNsg 'Microsoft.Network/networkSecurityGroups@2024-01-01' = {
  name: nsgName
  location: location
  tags: tags
  properties: {
    securityRules: [
      {
        name: 'DenyAllInbound'
        properties: {
          priority: 4096
          direction: 'Inbound'
          access: 'Deny'
          protocol: '*'
          sourcePortRange: '*'
          destinationPortRange: '*'
          sourceAddressPrefix: '*'
          destinationAddressPrefix: '*'
        }
      }
      {
        name: 'AllowAzureLoadBalancerInbound'
        properties: {
          priority: 4095
          direction: 'Inbound'
          access: 'Allow'
          protocol: '*'
          sourcePortRange: '*'
          destinationPortRange: '*'
          sourceAddressPrefix: 'AzureLoadBalancer'
          destinationAddressPrefix: '*'
        }
      }
      {
        name: 'AllowVnetInbound'
        properties: {
          priority: 4094
          direction: 'Inbound'
          access: 'Allow'
          protocol: '*'
          sourcePortRange: '*'
          destinationPortRange: '*'
          sourceAddressPrefix: 'VirtualNetwork'
          destinationAddressPrefix: 'VirtualNetwork'
        }
      }
    ]
  }
}

// -----------------------------------------------------------------------------
// Route Table - Force traffic through firewall
// -----------------------------------------------------------------------------

resource routeTable 'Microsoft.Network/routeTables@2024-01-01' = {
  name: routeTableName
  location: location
  tags: tags
  properties: {
    disableBgpRoutePropagation: true
    routes: [
      {
        name: 'default-to-firewall'
        properties: {
          addressPrefix: '0.0.0.0/0'
          nextHopType: 'VirtualAppliance'
          nextHopIpAddress: '10.0.0.4'
        }
      }
      {
        name: 'hub-to-firewall'
        properties: {
          addressPrefix: hubAddressPrefix
          nextHopType: 'VirtualAppliance'
          nextHopIpAddress: '10.0.0.4'
        }
      }
    ]
  }
}

// -----------------------------------------------------------------------------
// Hub Virtual Network
// -----------------------------------------------------------------------------

resource hubVnet 'Microsoft.Network/virtualNetworks@2024-01-01' = {
  name: hubVnetName
  location: location
  tags: tags
  properties: {
    addressSpace: {
      addressPrefixes: [hubAddressPrefix]
    }
    enableDdosProtection: environment == 'prod'
    subnets: [
      {
        name: 'AzureFirewallSubnet'
        properties: {
          addressPrefix: hubSubnets.firewall
        }
      }
      {
        name: 'AzureFirewallManagementSubnet'
        properties: {
          addressPrefix: hubSubnets.firewallManagement
        }
      }
      {
        name: 'AzureBastionSubnet'
        properties: {
          addressPrefix: hubSubnets.bastion
        }
      }
      {
        name: 'GatewaySubnet'
        properties: {
          addressPrefix: hubSubnets.gateway
        }
      }
      {
        name: 'snet-private-endpoints'
        properties: {
          addressPrefix: hubSubnets.privateEndpoints
          privateEndpointNetworkPolicies: 'Disabled'
          privateLinkServiceNetworkPolicies: 'Enabled'
        }
      }
      {
        name: 'snet-management'
        properties: {
          addressPrefix: hubSubnets.management
          networkSecurityGroup: {
            id: defaultNsg.id
          }
          routeTable: {
            id: routeTable.id
          }
        }
      }
    ]
  }
}

// -----------------------------------------------------------------------------
// Spoke Virtual Networks
// -----------------------------------------------------------------------------

resource spokeMonitoringVnet 'Microsoft.Network/virtualNetworks@2024-01-01' = {
  name: spokeMonitoringVnetName
  location: location
  tags: tags
  properties: {
    addressSpace: {
      addressPrefixes: [spokeMonitoringAddressPrefix]
    }
    subnets: [
      {
        name: 'snet-log-analytics'
        properties: {
          addressPrefix: monitoringSubnets.logAnalytics
          networkSecurityGroup: {
            id: defaultNsg.id
          }
          routeTable: {
            id: routeTable.id
          }
          privateEndpointNetworkPolicies: 'Disabled'
        }
      }
      {
        name: 'snet-automation'
        properties: {
          addressPrefix: monitoringSubnets.automation
          networkSecurityGroup: {
            id: defaultNsg.id
          }
          routeTable: {
            id: routeTable.id
          }
          delegations: [
            {
              name: 'Microsoft.Web.serverFarms'
              properties: {
                serviceName: 'Microsoft.Web/serverFarms'
              }
            }
          ]
        }
      }
      {
        name: 'snet-functions'
        properties: {
          addressPrefix: monitoringSubnets.functions
          networkSecurityGroup: {
            id: defaultNsg.id
          }
          routeTable: {
            id: routeTable.id
          }
          delegations: [
            {
              name: 'Microsoft.Web.serverFarms'
              properties: {
                serviceName: 'Microsoft.Web/serverFarms'
              }
            }
          ]
        }
      }
    ]
  }
}

resource spokeComputeVnet 'Microsoft.Network/virtualNetworks@2024-01-01' = {
  name: spokeComputeVnetName
  location: location
  tags: tags
  properties: {
    addressSpace: {
      addressPrefixes: [spokeComputeAddressPrefix]
    }
    subnets: [
      {
        name: 'snet-vms'
        properties: {
          addressPrefix: computeSubnets.vms
          networkSecurityGroup: {
            id: defaultNsg.id
          }
          routeTable: {
            id: routeTable.id
          }
        }
      }
      {
        name: 'snet-aks'
        properties: {
          addressPrefix: computeSubnets.aks
          networkSecurityGroup: {
            id: defaultNsg.id
          }
          routeTable: {
            id: routeTable.id
          }
        }
      }
      {
        name: 'snet-containers'
        properties: {
          addressPrefix: computeSubnets.containers
          networkSecurityGroup: {
            id: defaultNsg.id
          }
          routeTable: {
            id: routeTable.id
          }
          delegations: [
            {
              name: 'Microsoft.ContainerInstance'
              properties: {
                serviceName: 'Microsoft.ContainerInstance/containerGroups'
              }
            }
          ]
        }
      }
    ]
  }
}

// -----------------------------------------------------------------------------
// VNet Peering - Hub to Spokes
// -----------------------------------------------------------------------------

resource hubToMonitoringPeering 'Microsoft.Network/virtualNetworks/virtualNetworkPeerings@2024-01-01' = {
  parent: hubVnet
  name: 'peer-hub-to-monitoring'
  properties: {
    remoteVirtualNetwork: {
      id: spokeMonitoringVnet.id
    }
    allowVirtualNetworkAccess: true
    allowForwardedTraffic: true
    allowGatewayTransit: true
    useRemoteGateways: false
  }
}

resource monitoringToHubPeering 'Microsoft.Network/virtualNetworks/virtualNetworkPeerings@2024-01-01' = {
  parent: spokeMonitoringVnet
  name: 'peer-monitoring-to-hub'
  properties: {
    remoteVirtualNetwork: {
      id: hubVnet.id
    }
    allowVirtualNetworkAccess: true
    allowForwardedTraffic: true
    allowGatewayTransit: false
    useRemoteGateways: false
  }
}

resource hubToComputePeering 'Microsoft.Network/virtualNetworks/virtualNetworkPeerings@2024-01-01' = {
  parent: hubVnet
  name: 'peer-hub-to-compute'
  properties: {
    remoteVirtualNetwork: {
      id: spokeComputeVnet.id
    }
    allowVirtualNetworkAccess: true
    allowForwardedTraffic: true
    allowGatewayTransit: true
    useRemoteGateways: false
  }
}

resource computeToHubPeering 'Microsoft.Network/virtualNetworks/virtualNetworkPeerings@2024-01-01' = {
  parent: spokeComputeVnet
  name: 'peer-compute-to-hub'
  properties: {
    remoteVirtualNetwork: {
      id: hubVnet.id
    }
    allowVirtualNetworkAccess: true
    allowForwardedTraffic: true
    allowGatewayTransit: false
    useRemoteGateways: false
  }
}

// -----------------------------------------------------------------------------
// Azure Firewall Policy
// -----------------------------------------------------------------------------

resource firewallPolicy 'Microsoft.Network/firewallPolicies@2024-01-01' = {
  name: firewallPolicyName
  location: location
  tags: tags
  properties: {
    sku: {
      tier: environment == 'prod' ? 'Premium' : 'Standard'
    }
    threatIntelMode: 'Alert'
    threatIntelWhitelist: {
      fqdns: []
      ipAddresses: []
    }
    dnsSettings: {
      enableProxy: true
    }
    intrusionDetection: environment == 'prod' ? {
      mode: 'Alert'
      configuration: {
        signatureOverrides: []
        bypassTrafficSettings: []
      }
    } : null
  }
}

resource firewallPolicyRuleCollectionGroup 'Microsoft.Network/firewallPolicies/ruleCollectionGroups@2024-01-01' = {
  parent: firewallPolicy
  name: 'DefaultRuleCollectionGroup'
  properties: {
    priority: 100
    ruleCollections: [
      {
        ruleCollectionType: 'FirewallPolicyFilterRuleCollection'
        name: 'AllowAzureServices'
        priority: 100
        action: {
          type: 'Allow'
        }
        rules: [
          {
            ruleType: 'NetworkRule'
            name: 'AllowAzureMonitor'
            ipProtocols: ['TCP']
            sourceAddresses: ['10.0.0.0/8']
            destinationAddresses: ['AzureMonitor']
            destinationPorts: ['443']
          }
          {
            ruleType: 'NetworkRule'
            name: 'AllowAzureStorage'
            ipProtocols: ['TCP']
            sourceAddresses: ['10.0.0.0/8']
            destinationAddresses: ['Storage']
            destinationPorts: ['443']
          }
          {
            ruleType: 'NetworkRule'
            name: 'AllowAzureKeyVault'
            ipProtocols: ['TCP']
            sourceAddresses: ['10.0.0.0/8']
            destinationAddresses: ['AzureKeyVault']
            destinationPorts: ['443']
          }
        ]
      }
      {
        ruleCollectionType: 'FirewallPolicyFilterRuleCollection'
        name: 'AllowInfrastructure'
        priority: 200
        action: {
          type: 'Allow'
        }
        rules: [
          {
            ruleType: 'ApplicationRule'
            name: 'AllowMicrosoftUpdates'
            protocols: [
              {
                protocolType: 'Https'
                port: 443
              }
            ]
            sourceAddresses: ['10.0.0.0/8']
            targetFqdns: [
              '*.windowsupdate.microsoft.com'
              '*.update.microsoft.com'
              '*.windowsupdate.com'
              'download.microsoft.com'
            ]
          }
          {
            ruleType: 'ApplicationRule'
            name: 'AllowAzurePlatform'
            protocols: [
              {
                protocolType: 'Https'
                port: 443
              }
            ]
            sourceAddresses: ['10.0.0.0/8']
            targetFqdns: [
              '*.azure.com'
              '*.azure.net'
              '*.microsoft.com'
              '*.microsoftonline.com'
              '*.windows.net'
            ]
          }
        ]
      }
    ]
  }
}

// -----------------------------------------------------------------------------
// Azure Firewall
// -----------------------------------------------------------------------------

resource firewallPublicIp 'Microsoft.Network/publicIPAddresses@2024-01-01' = {
  name: 'pip-${firewallName}'
  location: location
  tags: tags
  sku: {
    name: 'Standard'
    tier: 'Regional'
  }
  zones: enableZoneRedundancy ? ['1', '2', '3'] : []
  properties: {
    publicIPAllocationMethod: 'Static'
    publicIPAddressVersion: 'IPv4'
  }
}

resource firewallManagementPublicIp 'Microsoft.Network/publicIPAddresses@2024-01-01' = {
  name: 'pip-${firewallName}-mgmt'
  location: location
  tags: tags
  sku: {
    name: 'Standard'
    tier: 'Regional'
  }
  zones: enableZoneRedundancy ? ['1', '2', '3'] : []
  properties: {
    publicIPAllocationMethod: 'Static'
    publicIPAddressVersion: 'IPv4'
  }
}

resource firewall 'Microsoft.Network/azureFirewalls@2024-01-01' = {
  name: firewallName
  location: location
  tags: tags
  zones: enableZoneRedundancy ? ['1', '2', '3'] : []
  properties: {
    sku: {
      name: 'AZFW_VNet'
      tier: environment == 'prod' ? 'Premium' : 'Standard'
    }
    firewallPolicy: {
      id: firewallPolicy.id
    }
    ipConfigurations: [
      {
        name: 'ipconfig1'
        properties: {
          subnet: {
            id: '${hubVnet.id}/subnets/AzureFirewallSubnet'
          }
          publicIPAddress: {
            id: firewallPublicIp.id
          }
        }
      }
    ]
    managementIpConfiguration: {
      name: 'mgmtipconfig'
      properties: {
        subnet: {
          id: '${hubVnet.id}/subnets/AzureFirewallManagementSubnet'
        }
        publicIPAddress: {
          id: firewallManagementPublicIp.id
        }
      }
    }
  }
}

// -----------------------------------------------------------------------------
// Azure Bastion
// -----------------------------------------------------------------------------

resource bastionPublicIp 'Microsoft.Network/publicIPAddresses@2024-01-01' = {
  name: 'pip-${bastionName}'
  location: location
  tags: tags
  sku: {
    name: 'Standard'
    tier: 'Regional'
  }
  zones: enableZoneRedundancy ? ['1', '2', '3'] : []
  properties: {
    publicIPAllocationMethod: 'Static'
    publicIPAddressVersion: 'IPv4'
  }
}

resource bastion 'Microsoft.Network/bastionHosts@2024-01-01' = {
  name: bastionName
  location: location
  tags: tags
  sku: {
    name: environment == 'prod' ? 'Standard' : 'Basic'
  }
  properties: {
    ipConfigurations: [
      {
        name: 'ipconfig1'
        properties: {
          subnet: {
            id: '${hubVnet.id}/subnets/AzureBastionSubnet'
          }
          publicIPAddress: {
            id: bastionPublicIp.id
          }
        }
      }
    ]
    enableTunneling: environment == 'prod'
    enableIpConnect: environment == 'prod'
    enableShareableLink: false
    disableCopyPaste: false
  }
}

// -----------------------------------------------------------------------------
// Private DNS Zones
// -----------------------------------------------------------------------------

var privateDnsZones = [
  'privatelink.monitor.azure.com'
  'privatelink.oms.opinsights.azure.com'
  'privatelink.ods.opinsights.azure.com'
  'privatelink.agentsvc.azure-automation.net'
  'privatelink.blob.${az.environment().suffixes.storage}'
  'privatelink.table.${az.environment().suffixes.storage}'
  'privatelink.queue.${az.environment().suffixes.storage}'
  'privatelink.file.${az.environment().suffixes.storage}'
  'privatelink.vaultcore.azure.net'
  'privatelink.azurewebsites.net'
]

resource privateDnsZone 'Microsoft.Network/privateDnsZones@2020-06-01' = [for zone in privateDnsZones: if (enablePrivateEndpoints) {
  name: zone
  location: 'global'
  tags: tags
}]

resource privateDnsZoneVnetLink 'Microsoft.Network/privateDnsZones/virtualNetworkLinks@2020-06-01' = [for (zone, i) in privateDnsZones: if (enablePrivateEndpoints) {
  parent: privateDnsZone[i]
  name: 'link-${hubVnetName}'
  location: 'global'
  tags: tags
  properties: {
    registrationEnabled: false
    virtualNetwork: {
      id: hubVnet.id
    }
  }
}]

// -----------------------------------------------------------------------------
// Outputs
// -----------------------------------------------------------------------------

output hubVnetId string = hubVnet.id
output hubVnetName string = hubVnet.name
output spokeMonitoringVnetId string = spokeMonitoringVnet.id
output spokeComputeVnetId string = spokeComputeVnet.id
output privateEndpointSubnetId string = '${hubVnet.id}/subnets/snet-private-endpoints'
output firewallPrivateIp string = firewall.properties.ipConfigurations[0].properties.privateIPAddress
output firewallPublicIp string = firewallPublicIp.properties.ipAddress
output bastionHostName string = bastion.name
output routeTableId string = routeTable.id
