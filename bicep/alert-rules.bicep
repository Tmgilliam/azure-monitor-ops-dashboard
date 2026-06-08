// =============================================================================
// alert-rules.bicep
// Azure Monitor Operations Dashboard — Alert Rules
//
// Creates:
//   - CPU metric alert: avg > 85% for 15 min (Sev1)
//   - Memory log alert: available < 10% (Sev1)
//   - Disk log alert: free < 15% (Sev2)
//   - VM unavailable log alert: heartbeat missing 5 min (Sev0)
//
// Author: Dr. Tatianna Gilliam — Cloud & AI Architect
// Prerequisites: Log Analytics workspace, Action Group, AMA deployed on VMs
// =============================================================================

targetScope = 'resourceGroup'

@description('Azure region for alert rule resources.')
param location string = resourceGroup().location

@description('Log Analytics workspace name where queries execute.')
param logAnalyticsWorkspaceName string

@description('Resource ID of the Action Group for alert notifications.')
param actionGroupId string

@description('Scope: resource group containing VMs to monitor.')
param targetResourceGroupName string = resourceGroup().name

@description('Tags applied to alert rules.')
param tags object = {
  Environment: 'Production'
  Project: 'AzureMonitorOpsDashboard'
  ManagedBy: 'Bicep'
}

resource workspace 'Microsoft.OperationalInsights/workspaces@2023-09-01' existing = {
  name: logAnalyticsWorkspaceName
}

// Scope for metric alerts — all VMs in target resource group
var targetResourceGroupId = resourceId('Microsoft.Resources/resourceGroups', targetResourceGroupName)

// =============================================================================
// ALERT 1: CPU Sustained High — Metric Alert (Sev1)
// =============================================================================
// DETECTS: Average platform CPU > 85% sustained for 15 minutes.
// THRESHOLD RATIONALE: 85% for 15 min catches real capacity issues while
//   ignoring backup spikes (typically 5-10 min). Lower thresholds page on
//   every scheduled task.
// FALSE-POSITIVE RISK: Medium — SQL index rebuilds, AV scans, patch cycles.
//   Mitigation: maintenance window suppression; review monthly.
// OPERATIONAL OUTCOME: Operator investigates process list before outage.
// =============================================================================

resource cpuAlert 'Microsoft.Insights/metricAlerts@2018-03-01' = {
  name: 'alert-vm-cpu-high-sev1'
  location: 'global'
  tags: tags
  properties: {
    description: 'Sev1: VM average CPU exceeds 85% for 15 minutes. Investigate runaway process or capacity constraint.'
    severity: 1
    enabled: true
    scopes: [
      targetResourceGroupId
    ]
    evaluationFrequency: 'PT5M'
    windowSize: 'PT15M'
    criteria: {
      'odata.type': 'Microsoft.Azure.Monitor.MultipleResourceMultipleMetricCriteria'
      allOf: [
        {
          name: 'CpuPercentageHigh'
          metricNamespace: 'Microsoft.Compute/virtualMachines'
          metricName: 'Percentage CPU'
          operator: 'GreaterThan'
          threshold: 85
          timeAggregation: 'Average'
          criterionType: 'StaticThresholdCriterion'
          dimensions: []
        }
      ]
    }
    autoMitigate: true
    actions: [
      {
        actionGroupId: actionGroupId
      }
    ]
  }
}

// =============================================================================
// ALERT 2: Memory Pressure — Scheduled Query Rule (Sev1)
// =============================================================================
// DETECTS: Available memory below 10% based on guest OS perf counter.
// THRESHOLD RATIONALE: 10% available memory precedes OOM kills and service
//   crashes. Lower threshold risks alerting after damage is done.
// FALSE-POSITIVE RISK: Low-Medium — large page cache on Linux can report
//   low available memory while system is healthy. Validate per OS profile.
// OPERATIONAL OUTCOME: Operator checks memory consumers before service failure.
// =============================================================================

resource memoryAlert 'Microsoft.Insights/scheduledQueryRules@2023-03-15-preview' = {
  name: 'alert-vm-memory-low-sev1'
  location: location
  tags: tags
  properties: {
    displayName: 'Sev1: VM Available Memory Below 10%'
    description: 'Guest OS available memory below 10%. Risk of service crash or OOM kill.'
    severity: 1
    enabled: true
    evaluationFrequency: 'PT5M'
    windowSize: 'PT15M'
    scopes: [
      workspace.id
    ]
    targetResourceTypes: [
      'Microsoft.Compute/virtualMachines'
    ]
    criteria: {
      allOf: [
        {
          query: '''
Perf
| where ObjectName == "Memory" and CounterName == "% Committed Bytes In Use"
| summarize LatestCommitted = max(CounterValue) by Computer, _ResourceId
| extend AvailablePct = 100 - LatestCommitted
| where AvailablePct < 10
| project Computer, _ResourceId, AvailablePct
'''
          timeAggregation: 'Count'
          operator: 'GreaterThan'
          threshold: 0
          failingPeriods: {
            numberOfEvaluationPeriods: 1
            minFailingPeriodsToAlert: 1
          }
        }
      ]
    }
    autoMitigate: true
    actions: {
      actionGroups: [
        actionGroupId
      ]
    }
  }
}

// =============================================================================
// ALERT 3: Disk Space Low — Scheduled Query Rule (Sev2)
// =============================================================================
// DETECTS: Any logical disk with free space below 15%.
// THRESHOLD RATIONALE: 15% provides days of lead time for ticket-based
//   remediation. Disk full is predictable — this should never be Sev0.
// FALSE-POSITIVE RISK: Low — disk consumption is slow and steady. Sudden
//   drops indicate log explosion (investigate, not dismiss).
// OPERATIONAL OUTCOME: Ticket created with drive letter and VM name for
//   cleanup or expansion. No overnight page.
// =============================================================================

resource diskAlert 'Microsoft.Insights/scheduledQueryRules@2023-03-15-preview' = {
  name: 'alert-vm-disk-low-sev2'
  location: location
  tags: tags
  properties: {
    displayName: 'Sev2: VM Disk Free Space Below 15%'
    description: 'Logical disk free space below 15%. Create ticket for cleanup or expansion.'
    severity: 2
    enabled: true
    evaluationFrequency: 'PT15M'
    windowSize: 'PT1H'
    scopes: [
      workspace.id
    ]
    targetResourceTypes: [
      'Microsoft.Compute/virtualMachines'
    ]
    criteria: {
      allOf: [
        {
          query: '''
Perf
| where ObjectName == "Logical Disk" and CounterName == "% Free Space"
| where InstanceName !endswith "_Total"
| summarize MinFreePct = min(CounterValue) by Computer, DriveLetter = InstanceName, _ResourceId
| where MinFreePct < 15
| project Computer, DriveLetter, MinFreePct, _ResourceId
'''
          timeAggregation: 'Count'
          operator: 'GreaterThan'
          threshold: 0
          failingPeriods: {
            numberOfEvaluationPeriods: 1
            minFailingPeriodsToAlert: 1
          }
        }
      ]
    }
    autoMitigate: true
    actions: {
      actionGroups: [
        actionGroupId
      ]
    }
  }
}

// =============================================================================
// ALERT 4: VM Unavailable — Scheduled Query Rule (Sev0)
// =============================================================================
// DETECTS: VM has not sent a Heartbeat record in 5 minutes.
// THRESHOLD RATIONALE: 5 minutes balances fast detection against brief agent
//   restarts during patching. Missing heartbeat = VM down OR agent broken —
//   both require immediate attention.
// FALSE-POSITIVE RISK: Medium during planned maintenance. Mitigation:
//   maintenance window suppression in Azure Monitor; change calendar sync.
// OPERATIONAL OUTCOME: Pages on-call. Triggers vm-restart-runbook for
//   diagnostic collection and conditional restart.
// =============================================================================

resource heartbeatAlert 'Microsoft.Insights/scheduledQueryRules@2023-03-15-preview' = {
  name: 'alert-vm-heartbeat-missing-sev0'
  location: location
  tags: tags
  properties: {
    displayName: 'Sev0: VM Heartbeat Missing for 5 Minutes'
    description: 'VM not reporting heartbeat. VM may be down or monitoring agent failed. Page on-call immediately.'
    severity: 0
    enabled: true
    evaluationFrequency: 'PT5M'
    windowSize: 'PT5M'
    scopes: [
      workspace.id
    ]
    targetResourceTypes: [
      'Microsoft.Compute/virtualMachines'
    ]
    criteria: {
      allOf: [
        {
          query: '''
let ExpectedVms = Heartbeat
| where TimeGenerated > ago(1d)
| summarize by Computer, _ResourceId;
ExpectedVms
| join kind=leftanti (
    Heartbeat
    | where TimeGenerated > ago(5m)
    | summarize by Computer
) on Computer
| project Computer, _ResourceId, LastSeen = "No heartbeat in 5 minutes"
'''
          timeAggregation: 'Count'
          operator: 'GreaterThan'
          threshold: 0
          failingPeriods: {
            numberOfEvaluationPeriods: 1
            minFailingPeriodsToAlert: 1
          }
        }
      ]
    }
    autoMitigate: true
    actions: {
      actionGroups: [
        actionGroupId
      ]
    }
  }
}

output cpuAlertId string = cpuAlert.id
output memoryAlertId string = memoryAlert.id
output diskAlertId string = diskAlert.id
output heartbeatAlertId string = heartbeatAlert.id
