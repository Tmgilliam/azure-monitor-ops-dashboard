// =============================================================================
// log-analytics-workspace.bicep
// Azure Monitor Operations Dashboard — Log Analytics + VM Data Collection
//
// Creates:
//   - Log Analytics workspace with configurable retention
//   - VM Insights solution
//   - Data Collection Endpoint (required for AMA)
//   - Data Collection Rule for VM telemetry (CPU, memory, disk, events, syslog)
//   - DCR association scoped to a VM resource group
//
// Author: Dr. Tatianna Gilliam — Cloud & AI Architect
// Scope: Resource group (deploy to rg-monitoring-prod or platform RG)
// =============================================================================

targetScope = 'resourceGroup'

@description('Log Analytics workspace name. Convention: law-ops-{tier}-{region}')
param workspaceName string = 'law-ops-prod-eastus'

@description('Azure region for all resources.')
param location string = resourceGroup().location

@description('Log retention in days. 90 days for production; 30-60 for non-prod.')
@minValue(30)
@maxValue(730)
param retentionInDays int = 90

@description('Resource group containing VMs to associate with the DCR.')
param vmResourceGroupName string

@description('Data Collection Endpoint name for Azure Monitor Agent.')
param dceName string = 'dce-ops-prod'

@description('Data Collection Rule name for standard VM telemetry.')
param dcrName string = 'dcr-vm-standard-prod'

@description('Tags applied to all monitoring resources.')
param tags object = {
  Environment: 'Production'
  Project: 'AzureMonitorOpsDashboard'
  Owner: 'CloudOperations'
  ManagedBy: 'Bicep'
}

// -----------------------------------------------------------------------------
// Log Analytics Workspace
// Operational outcome: single query surface for 1,900 VMs in this environment
// tier. Retention aligned to incident investigation window (90d prod).
// -----------------------------------------------------------------------------

resource workspace 'Microsoft.OperationalInsights/workspaces@2023-09-01' = {
  name: workspaceName
  location: location
  tags: tags
  properties: {
    sku: {
      name: 'PerGB2018'
    }
    retentionInDays: retentionInDays
    features: {
      enableLogAccessUsingOnlyResourcePermissions: true
    }
    publicNetworkAccessForIngestion: 'Enabled'
    publicNetworkAccessForQuery: 'Enabled'
  }
}

// -----------------------------------------------------------------------------
// VM Insights Solution
// Enables VM Insights experience in Azure Monitor portal and InsightsMetrics
// table population for workbook visualizations.
// -----------------------------------------------------------------------------

resource vmInsightsSolution 'Microsoft.OperationsManagement/solutions@2015-11-01-preview' = {
  name: 'VMInsights(${workspace.name})'
  location: location
  tags: tags
  plan: {
    name: 'VMInsights(${workspace.name})'
    publisher: 'Microsoft'
    product: 'OMSGallery/VMInsights'
    promotionCode: ''
  }
  properties: {
    workspaceResourceId: workspace.id
  }
}

// -----------------------------------------------------------------------------
// Data Collection Endpoint
// Required for Azure Monitor Agent (AMA). One DCE per region per environment.
// -----------------------------------------------------------------------------

resource dce 'Microsoft.Insights/dataCollectionEndpoints@2022-06-01' = {
  name: dceName
  location: location
  tags: tags
  kind: 'Linux'
  properties: {
    networkAcls: {
      publicNetworkAccess: 'Enabled'
    }
  }
}

// -----------------------------------------------------------------------------
// Data Collection Rule — Standard VM Telemetry
// Defines what AMA collects from associated VMs. Scoped by resource group
// association below — not per-VM configuration.
//
// Collects:
//   - CPU, memory, disk performance counters
//   - Windows System/Application event logs (Error, Warning)
//   - Linux syslog (auth, daemon, syslog facilities)
// -----------------------------------------------------------------------------

resource dcr 'Microsoft.Insights/dataCollectionRules@2022-06-01' = {
  name: dcrName
  location: location
  tags: tags
  kind: 'Windows'
  properties: {
    dataCollectionEndpointId: dce.id
    description: 'Standard VM telemetry for production operations monitoring'
    dataSources: {
      performanceCounters: [
        {
          name: 'perfCountersCpuMem'
          streams: [
            'Microsoft-Perf'
          ]
          samplingFrequencyInSeconds: 60
          counterSpecifiers: [
            '\\Processor(_Total)\\% Processor Time'
            '\\Memory\\% Committed Bytes In Use'
            '\\Memory\\Available MBytes'
            '\\LogicalDisk(*)\\% Free Space'
            '\\LogicalDisk(*)\\Disk Reads/sec'
            '\\LogicalDisk(*)\\Disk Writes/sec'
          ]
        }
      ]
      windowsEventLogs: [
        {
          name: 'eventLogsSystemApp'
          streams: [
            'Microsoft-Event'
          ]
          xPathQueries: [
            'System!*[System[(Level=1 or Level=2 or Level=3)]]'
            'Application!*[System[(Level=1 or Level=2 or Level=3)]]'
          ]
        }
      ]
      syslog: [
        {
          name: 'syslogLinux'
          streams: [
            'Microsoft-Syslog'
          ]
          facilityNames: [
            'auth'
            'authpriv'
            'daemon'
            'syslog'
          ]
          logLevels: [
            'Warning'
            'Error'
            'Critical'
            'Alert'
            'Emergency'
          ]
        }
      ]
    }
    destinations: {
      logAnalytics: [
        {
          workspaceResourceId: workspace.id
          name: 'logAnalyticsDestination'
        }
      ]
    }
    dataFlows: [
      {
        streams: [
          'Microsoft-Perf'
          'Microsoft-Event'
          'Microsoft-Syslog'
        ]
        destinations: [
          'logAnalyticsDestination'
        ]
      }
    ]
  }
}

// -----------------------------------------------------------------------------
// DCR Association — VM Resource Group
// All VMs in the target resource group inherit this DCR. For 1,900 VMs across
// multiple RGs, deploy additional associations or use Azure Policy for
// tag-based association at scale.
// -----------------------------------------------------------------------------

resource dcrAssociation 'Microsoft.Insights/dataCollectionRuleAssociations@2022-06-01' = {
  name: 'assoc-${dcrName}-${vmResourceGroupName}'
  scope: resourceGroup(vmResourceGroupName)
  properties: {
    dataCollectionRuleId: dcr.id
    description: 'Associate standard VM telemetry DCR with ${vmResourceGroupName}'
  }
}

output workspaceId string = workspace.id
output workspaceName string = workspace.name
output customerId string = workspace.properties.customerId
output dcrId string = dcr.id
output dceId string = dce.id
output vmInsightsSolutionId string = vmInsightsSolution.id
