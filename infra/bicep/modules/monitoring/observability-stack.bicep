// =============================================================================
// Observability Stack Module
// =============================================================================
// Enterprise-grade monitoring with Log Analytics, Application Insights,
// Data Collection Rules, Azure Monitor Agent, and AIOps capabilities
// =============================================================================

@description('Azure region for resources')
param location string

@description('Environment name')
param environment string

@description('Naming prefix for resources')
param namingPrefix string

@description('Log retention in days')
param logRetentionDays int

@description('Enable private endpoints')
param enablePrivateEndpoints bool

@description('VNet ID for private endpoints')
param vnetId string

@description('Subnet ID for private endpoints')
param subnetId string

@description('Key Vault resource ID')
param keyVaultId string

@description('Enable AIOps features')
param enableAIOps bool

@description('Resource tags')
param tags object

// -----------------------------------------------------------------------------
// Variables
// -----------------------------------------------------------------------------

var lawName = 'law-${namingPrefix}-${location}'
var appInsightsName = 'appi-${namingPrefix}-${location}'
var dceNameVm = 'dce-${namingPrefix}-vm-${location}'
var dceNameApp = 'dce-${namingPrefix}-app-${location}'
var ampwName = 'ampw-${namingPrefix}-${location}'
var agName = 'ag-${namingPrefix}-oncall'

// Data Collection Rule names
var dcrVmPerfName = 'dcr-${namingPrefix}-vm-perf'
var dcrVmSecurityName = 'dcr-${namingPrefix}-vm-security'
var dcrAppTracesName = 'dcr-${namingPrefix}-app-traces'

// -----------------------------------------------------------------------------
// Log Analytics Workspace - Central telemetry store
// -----------------------------------------------------------------------------

resource logAnalyticsWorkspace 'Microsoft.OperationalInsights/workspaces@2023-09-01' = {
  name: lawName
  location: location
  tags: tags
  properties: {
    sku: {
      name: environment == 'prod' ? 'PerGB2018' : 'PerGB2018'
    }
    retentionInDays: logRetentionDays
    features: {
      enableLogAccessUsingOnlyResourcePermissions: true
      enableDataExport: true
      immediatePurgeDataOn30Days: false
    }
    workspaceCapping: {
      dailyQuotaGb: environment == 'prod' ? 100 : 10
    }
    publicNetworkAccessForIngestion: enablePrivateEndpoints ? 'Disabled' : 'Enabled'
    publicNetworkAccessForQuery: enablePrivateEndpoints ? 'Disabled' : 'Enabled'
  }
}

// Enable Sentinel for security analytics (production only)
resource sentinelSolution 'Microsoft.OperationsManagement/solutions@2015-11-01-preview' = if (environment == 'prod') {
  name: 'SecurityInsights(${lawName})'
  location: location
  tags: tags
  plan: {
    name: 'SecurityInsights(${lawName})'
    publisher: 'Microsoft'
    product: 'OMSGallery/SecurityInsights'
    promotionCode: ''
  }
  properties: {
    workspaceResourceId: logAnalyticsWorkspace.id
  }
}

// -----------------------------------------------------------------------------
// Application Insights - Distributed tracing and APM
// -----------------------------------------------------------------------------

resource appInsights 'Microsoft.Insights/components@2020-02-02' = {
  name: appInsightsName
  location: location
  tags: tags
  kind: 'web'
  properties: {
    Application_Type: 'web'
    WorkspaceResourceId: logAnalyticsWorkspace.id
    IngestionMode: 'LogAnalytics'
    publicNetworkAccessForIngestion: enablePrivateEndpoints ? 'Disabled' : 'Enabled'
    publicNetworkAccessForQuery: enablePrivateEndpoints ? 'Disabled' : 'Enabled'
    RetentionInDays: logRetentionDays
    DisableIpMasking: false
    DisableLocalAuth: true
    ForceCustomerStorageForProfiler: false
  }
}

// -----------------------------------------------------------------------------
// Azure Monitor Private Link Scope (AMPLS)
// -----------------------------------------------------------------------------

resource privateLinkScope 'microsoft.insights/privateLinkScopes@2021-07-01-preview' = if (enablePrivateEndpoints) {
  name: ampwName
  location: 'global'
  tags: tags
  properties: {
    accessModeSettings: {
      ingestionAccessMode: 'PrivateOnly'
      queryAccessMode: 'PrivateOnly'
    }
  }
}

resource amplsLawConnection 'Microsoft.Insights/privateLinkScopes/scopedResources@2021-07-01-preview' = if (enablePrivateEndpoints) {
  parent: privateLinkScope
  name: 'law-connection'
  properties: {
    linkedResourceId: logAnalyticsWorkspace.id
  }
}

resource amplsAppInsightsConnection 'Microsoft.Insights/privateLinkScopes/scopedResources@2021-07-01-preview' = if (enablePrivateEndpoints) {
  parent: privateLinkScope
  name: 'appi-connection'
  properties: {
    linkedResourceId: appInsights.id
  }
}

// -----------------------------------------------------------------------------
// Data Collection Endpoints
// -----------------------------------------------------------------------------

resource dceVm 'Microsoft.Insights/dataCollectionEndpoints@2023-03-11' = {
  name: dceNameVm
  location: location
  tags: tags
  kind: 'Linux'
  properties: {
    networkAcls: {
      publicNetworkAccess: enablePrivateEndpoints ? 'Disabled' : 'Enabled'
    }
  }
}

resource dceApp 'Microsoft.Insights/dataCollectionEndpoints@2023-03-11' = {
  name: dceNameApp
  location: location
  tags: tags
  kind: 'Windows'
  properties: {
    networkAcls: {
      publicNetworkAccess: enablePrivateEndpoints ? 'Disabled' : 'Enabled'
    }
  }
}

// -----------------------------------------------------------------------------
// Data Collection Rules - VM Performance
// -----------------------------------------------------------------------------

resource dcrVmPerf 'Microsoft.Insights/dataCollectionRules@2023-03-11' = {
  name: dcrVmPerfName
  location: location
  tags: union(tags, { purpose: 'vm-performance' })
  kind: 'Linux'
  properties: {
    dataCollectionEndpointId: dceVm.id
    streamDeclarations: {}
    dataSources: {
      performanceCounters: [
        {
          name: 'perfCounterDataSource'
          streams: ['Microsoft-Perf']
          samplingFrequencyInSeconds: 60
          counterSpecifiers: [
            '\\Processor Information(_Total)\\% Processor Time'
            '\\Processor Information(_Total)\\% Privileged Time'
            '\\Processor Information(_Total)\\% User Time'
            '\\Memory\\% Committed Bytes In Use'
            '\\Memory\\Available Bytes'
            '\\Memory\\Pages/sec'
            '\\LogicalDisk(_Total)\\% Free Space'
            '\\LogicalDisk(_Total)\\Free Megabytes'
            '\\LogicalDisk(_Total)\\Disk Reads/sec'
            '\\LogicalDisk(_Total)\\Disk Writes/sec'
            '\\LogicalDisk(_Total)\\Disk Read Bytes/sec'
            '\\LogicalDisk(_Total)\\Disk Write Bytes/sec'
            '\\Network Interface(*)\\Bytes Received/sec'
            '\\Network Interface(*)\\Bytes Sent/sec'
            '\\Network Interface(*)\\Packets Received Errors'
            '\\Network Interface(*)\\Packets Outbound Errors'
            '\\System\\Processor Queue Length'
            '\\System\\Context Switches/sec'
          ]
        }
      ]
      syslog: [
        {
          name: 'syslogDataSource'
          streams: ['Microsoft-Syslog']
          facilityNames: [
            'auth'
            'authpriv'
            'cron'
            'daemon'
            'kern'
            'local0'
            'local1'
            'local2'
            'local3'
            'local4'
            'local5'
            'local6'
            'local7'
            'syslog'
            'user'
          ]
          logLevels: ['Warning', 'Error', 'Critical', 'Alert', 'Emergency']
        }
      ]
    }
    destinations: {
      logAnalytics: [
        {
          workspaceResourceId: logAnalyticsWorkspace.id
          name: 'la-destination'
        }
      ]
    }
    dataFlows: [
      {
        streams: ['Microsoft-Perf', 'Microsoft-Syslog']
        destinations: ['la-destination']
      }
    ]
  }
}

// -----------------------------------------------------------------------------
// Data Collection Rules - VM Security Events
// -----------------------------------------------------------------------------

resource dcrVmSecurity 'Microsoft.Insights/dataCollectionRules@2023-03-11' = {
  name: dcrVmSecurityName
  location: location
  tags: union(tags, { purpose: 'vm-security' })
  kind: 'Windows'
  properties: {
    dataCollectionEndpointId: dceVm.id
    dataSources: {
      windowsEventLogs: [
        {
          name: 'securityEventLogs'
          streams: ['Microsoft-SecurityEvent']
          xPathQueries: [
            'Security!*[System[(EventID=4624 or EventID=4625 or EventID=4634 or EventID=4648 or EventID=4672 or EventID=4688 or EventID=4697 or EventID=4698 or EventID=4720 or EventID=4722 or EventID=4723 or EventID=4724 or EventID=4725 or EventID=4726 or EventID=4732 or EventID=4756 or EventID=4768 or EventID=4769 or EventID=4771 or EventID=4776 or EventID=5140 or EventID=5145)]]'
          ]
        }
        {
          name: 'systemEventLogs'
          streams: ['Microsoft-Event']
          xPathQueries: [
            'System!*[System[(Level=1 or Level=2 or Level=3)]]'
            'Application!*[System[(Level=1 or Level=2 or Level=3)]]'
          ]
        }
      ]
    }
    destinations: {
      logAnalytics: [
        {
          workspaceResourceId: logAnalyticsWorkspace.id
          name: 'la-security-destination'
        }
      ]
    }
    dataFlows: [
      {
        streams: ['Microsoft-SecurityEvent', 'Microsoft-Event']
        destinations: ['la-security-destination']
      }
    ]
  }
}

// -----------------------------------------------------------------------------
// Action Group - Alert routing
// -----------------------------------------------------------------------------

resource actionGroup 'Microsoft.Insights/actionGroups@2023-09-01-preview' = {
  name: agName
  location: 'global'
  tags: tags
  properties: {
    groupShortName: 'OpsOnCall'
    enabled: true
    emailReceivers: [
      {
        name: 'OpsTeamEmail'
        emailAddress: 'ops-alerts@example.com'
        useCommonAlertSchema: true
      }
    ]
    webhookReceivers: [
      {
        name: 'PagerDutyIntegration'
        serviceUri: 'https://events.pagerduty.com/integration/${environment}/enqueue'
        useCommonAlertSchema: true
        useAadAuth: false
      }
    ]
    armRoleReceivers: [
      {
        name: 'MonitoringContributors'
        roleId: '749f88d5-cbae-40b8-bcfc-e573ddc772fa'
        useCommonAlertSchema: true
      }
    ]
  }
}

// -----------------------------------------------------------------------------
// Scheduled Query Rules - AIOps Anomaly Detection
// -----------------------------------------------------------------------------

resource cpuAnomalyAlert 'Microsoft.Insights/scheduledQueryRules@2023-03-15-preview' = if (enableAIOps) {
  name: 'alert-${namingPrefix}-cpu-anomaly'
  location: location
  tags: union(tags, { alertType: 'aiops-anomaly' })
  properties: {
    displayName: 'CPU Usage Anomaly Detection'
    description: 'Detects anomalous CPU usage patterns using time-series analysis'
    severity: 2
    enabled: true
    evaluationFrequency: 'PT5M'
    scopes: [logAnalyticsWorkspace.id]
    windowSize: 'PT1H'
    criteria: {
      allOf: [
        {
          query: '''
            Perf
            | where ObjectName == "Processor Information" and CounterName == "% Processor Time"
            | where InstanceName == "_Total"
            | summarize AvgCPU = avg(CounterValue), StdDev = stdev(CounterValue) by Computer, bin(TimeGenerated, 5m)
            | extend Anomaly = iff(AvgCPU > 85 and StdDev > 10, 1, 0)
            | where Anomaly == 1
          '''
          timeAggregation: 'Count'
          dimensions: [
            {
              name: 'Computer'
              operator: 'Include'
              values: ['*']
            }
          ]
          operator: 'GreaterThan'
          threshold: 0
          failingPeriods: {
            numberOfEvaluationPeriods: 3
            minFailingPeriodsToAlert: 2
          }
        }
      ]
    }
    autoMitigate: true
    actions: {
      actionGroups: [actionGroup.id]
      customProperties: {
        alertCategory: 'performance'
        automationRunbook: 'Invoke-CpuDiagnostics'
      }
    }
  }
}

resource memoryLeakDetection 'Microsoft.Insights/scheduledQueryRules@2023-03-15-preview' = if (enableAIOps) {
  name: 'alert-${namingPrefix}-memory-leak'
  location: location
  tags: union(tags, { alertType: 'aiops-pattern' })
  properties: {
    displayName: 'Memory Leak Pattern Detection'
    description: 'Detects gradual memory consumption patterns indicative of memory leaks'
    severity: 2
    enabled: true
    evaluationFrequency: 'PT15M'
    scopes: [logAnalyticsWorkspace.id]
    windowSize: 'PT6H'
    criteria: {
      allOf: [
        {
          query: '''
            Perf
            | where ObjectName == "Memory" and CounterName == "% Committed Bytes In Use"
            | summarize AvgMem = avg(CounterValue) by Computer, bin(TimeGenerated, 15m)
            | order by Computer, TimeGenerated asc
            | serialize
            | extend PrevMem = prev(AvgMem, 1), PrevComputer = prev(Computer, 1)
            | where Computer == PrevComputer
            | extend MemDelta = AvgMem - PrevMem
            | summarize ConsecutiveIncreases = countif(MemDelta > 0.5) by Computer
            | where ConsecutiveIncreases >= 20
          '''
          timeAggregation: 'Count'
          dimensions: [
            {
              name: 'Computer'
              operator: 'Include'
              values: ['*']
            }
          ]
          operator: 'GreaterThan'
          threshold: 0
          failingPeriods: {
            numberOfEvaluationPeriods: 1
            minFailingPeriodsToAlert: 1
          }
        }
      ]
    }
    autoMitigate: false
    actions: {
      actionGroups: [actionGroup.id]
      customProperties: {
        alertCategory: 'performance'
        severity: 'medium'
        automationRunbook: 'Invoke-MemoryDiagnostics'
      }
    }
  }
}

// -----------------------------------------------------------------------------
// Outputs
// -----------------------------------------------------------------------------

output logAnalyticsWorkspaceId string = logAnalyticsWorkspace.id
output logAnalyticsWorkspaceName string = logAnalyticsWorkspace.name
output appInsightsConnectionString string = appInsights.properties.ConnectionString
output appInsightsInstrumentationKey string = appInsights.properties.InstrumentationKey
output dataCollectionEndpointId string = dceVm.id
output dcrVmPerfId string = dcrVmPerf.id
output dcrVmSecurityId string = dcrVmSecurity.id
output actionGroupId string = actionGroup.id
output privateLinkScopeId string = enablePrivateEndpoints ? privateLinkScope.id : ''
