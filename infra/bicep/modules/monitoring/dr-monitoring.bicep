// =============================================================================
// Disaster Recovery Monitoring Module
// =============================================================================
// Secondary region monitoring infrastructure for business continuity
// =============================================================================

@description('Azure region for DR resources')
param location string

@description('Environment name')
param environment string

@description('Naming prefix for resources')
param namingPrefix string

@description('Primary Log Analytics Workspace ID')
param primaryLogAnalyticsWorkspaceId string

@description('Resource tags')
param tags object

// -----------------------------------------------------------------------------
// Variables
// -----------------------------------------------------------------------------

var drLawName = 'law-${namingPrefix}-dr-${location}'
var drAppInsightsName = 'appi-${namingPrefix}-dr-${location}'

// -----------------------------------------------------------------------------
// DR Log Analytics Workspace
// -----------------------------------------------------------------------------

resource drLogAnalyticsWorkspace 'Microsoft.OperationalInsights/workspaces@2023-09-01' = {
  name: drLawName
  location: location
  tags: union(tags, { purpose: 'disaster-recovery' })
  properties: {
    sku: {
      name: 'PerGB2018'
    }
    retentionInDays: 90
    features: {
      enableLogAccessUsingOnlyResourcePermissions: true
    }
    workspaceCapping: {
      dailyQuotaGb: 10
    }
  }
}

// -----------------------------------------------------------------------------
// DR Application Insights
// -----------------------------------------------------------------------------

resource drAppInsights 'Microsoft.Insights/components@2020-02-02' = {
  name: drAppInsightsName
  location: location
  tags: union(tags, { purpose: 'disaster-recovery' })
  kind: 'web'
  properties: {
    Application_Type: 'web'
    WorkspaceResourceId: drLogAnalyticsWorkspace.id
    IngestionMode: 'LogAnalytics'
    DisableLocalAuth: true
  }
}

// -----------------------------------------------------------------------------
// Cross-Region Workspace Link (for federated queries)
// -----------------------------------------------------------------------------

resource workspaceLink 'Microsoft.OperationalInsights/workspaces/linkedServices@2020-08-01' = {
  parent: drLogAnalyticsWorkspace
  name: 'primary-workspace-link'
  properties: {
    resourceId: primaryLogAnalyticsWorkspaceId
  }
}

// -----------------------------------------------------------------------------
// DR Action Group
// -----------------------------------------------------------------------------

resource drActionGroup 'Microsoft.Insights/actionGroups@2023-09-01-preview' = {
  name: 'ag-${namingPrefix}-dr-oncall'
  location: 'global'
  tags: tags
  properties: {
    groupShortName: 'DROnCall'
    enabled: true
    emailReceivers: [
      {
        name: 'DRTeamEmail'
        emailAddress: 'dr-alerts@example.com'
        useCommonAlertSchema: true
      }
    ]
    smsReceivers: [
      {
        name: 'DROnCallSMS'
        countryCode: '1'
        phoneNumber: '5551234567'
      }
    ]
  }
}

// -----------------------------------------------------------------------------
// DR Health Alerts
// -----------------------------------------------------------------------------

resource primaryRegionHealthAlert 'Microsoft.Insights/scheduledQueryRules@2023-03-15-preview' = {
  name: 'alert-${namingPrefix}-primary-region-health'
  location: location
  tags: union(tags, { alertType: 'dr-health' })
  properties: {
    displayName: 'Primary Region Health Check'
    description: 'Alert when primary region monitoring becomes unavailable'
    severity: 0
    enabled: true
    evaluationFrequency: 'PT5M'
    scopes: [drLogAnalyticsWorkspace.id]
    windowSize: 'PT15M'
    criteria: {
      allOf: [
        {
          query: '''
            Heartbeat
            | where TimeGenerated > ago(15m)
            | summarize LastHeartbeat = max(TimeGenerated) by Computer
            | where LastHeartbeat < ago(10m)
            | count
          '''
          timeAggregation: 'Count'
          operator: 'GreaterThan'
          threshold: 5
          failingPeriods: {
            numberOfEvaluationPeriods: 3
            minFailingPeriodsToAlert: 3
          }
        }
      ]
    }
    autoMitigate: false
    actions: {
      actionGroups: [drActionGroup.id]
      customProperties: {
        alertCategory: 'disaster-recovery'
        runbookUrl: 'https://docs.example.com/dr-failover-runbook'
      }
    }
  }
}

// -----------------------------------------------------------------------------
// Outputs
// -----------------------------------------------------------------------------

output drLogAnalyticsWorkspaceId string = drLogAnalyticsWorkspace.id
output drLogAnalyticsWorkspaceName string = drLogAnalyticsWorkspace.name
output drAppInsightsConnectionString string = drAppInsights.properties.ConnectionString
output drActionGroupId string = drActionGroup.id
