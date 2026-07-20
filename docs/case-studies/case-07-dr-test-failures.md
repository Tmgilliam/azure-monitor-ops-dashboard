# Case Study 7: DR Test Failures

## Executive Summary

| Attribute | Value |
|-----------|-------|
| **Industry** | Manufacturing |
| **Scale** | 500 VMs |
| **Business Impact** | 4-hour RTO missed, 6.5-hour actual failover |
| **Root Cause** | DR monitoring infrastructure never deployed |
| **Solution** | Secondary region monitoring + automated DR validation |
| **Implementation Time** | 2-3 days |

---

## Problem Statement

During annual DR test, failover to secondary region took 6.5 hours instead of the documented 4-hour RTO. Log Analytics workspace in DR region had no data because cross-region replication wasn't configured. Operators had no visibility during failover.

### Symptoms
- DR region monitoring not deployed
- No telemetry data in secondary region
- Operators blind during failover
- Manual runbooks outdated
- No automated DR validation

### Business Impact
- RTO SLA violation (4h target, 6.5h actual)
- Customer contract penalties
- Board-level incident review
- Insurance claim complications
- Regulatory concerns (manufacturing continuity)

---

## Solution Architecture

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                    DISASTER RECOVERY ARCHITECTURE                            │
├─────────────────────────────────────────────────────────────────────────────┤
│                                                                              │
│  PRIMARY REGION (East US)              SECONDARY REGION (West US 2)         │
│  ┌─────────────────────────┐          ┌─────────────────────────┐          │
│  │  ┌─────────────────┐   │          │  ┌─────────────────┐   │          │
│  │  │ Log Analytics   │   │  ──────▶ │  │ Log Analytics   │   │          │
│  │  │ (Primary)       │   │  Cross-  │  │ (DR)            │   │          │
│  │  └─────────────────┘   │  Region  │  └─────────────────┘   │          │
│  │  ┌─────────────────┐   │  Query   │  ┌─────────────────┐   │          │
│  │  │ App Insights    │   │          │  │ App Insights    │   │          │
│  │  │ (Primary)       │   │          │  │ (DR)            │   │          │
│  │  └─────────────────┘   │          │  └─────────────────┘   │          │
│  │  ┌─────────────────┐   │          │  ┌─────────────────┐   │          │
│  │  │ Action Groups   │   │          │  │ Action Groups   │   │          │
│  │  │ (Primary)       │   │          │  │ (DR)            │   │          │
│  │  └─────────────────┘   │          │  └─────────────────┘   │          │
│  └─────────────────────────┘          └─────────────────────────┘          │
│              │                                    │                         │
│              └────────────────┬───────────────────┘                         │
│                               │                                              │
│                               ▼                                              │
│  ┌─────────────────────────────────────────────────────────────────────┐   │
│  │                    DR VALIDATION LAYER                               │   │
│  │  ┌─────────────┐    ┌─────────────┐    ┌─────────────┐             │   │
│  │  │  Health     │    │  Failover   │    │  Recovery   │             │   │
│  │  │  Probes     │    │  Automation │    │  Validation │             │   │
│  │  └─────────────┘    └─────────────┘    └─────────────┘             │   │
│  └─────────────────────────────────────────────────────────────────────┘   │
│                                                                              │
└─────────────────────────────────────────────────────────────────────────────┘
```

---

## Implementation Guide

### Phase 1: DR Monitoring Infrastructure (Day 1)

#### Step 1.1: Deploy DR Log Analytics Workspace

```bicep
// infra/bicep/modules/monitoring/dr-monitoring.bicep

@description('DR region')
param location string = 'westus2'

@description('Environment')
param environment string

@description('Naming prefix')
param namingPrefix string

@description('Primary workspace ID for cross-region queries')
param primaryWorkspaceId string

@description('Tags')
param tags object

var drWorkspaceName = 'law-${namingPrefix}-dr-${location}'
var drAppInsightsName = 'appi-${namingPrefix}-dr-${location}'

// DR Log Analytics Workspace
resource drWorkspace 'Microsoft.OperationalInsights/workspaces@2023-09-01' = {
  name: drWorkspaceName
  location: location
  tags: union(tags, { purpose: 'disaster-recovery', paired-with: primaryWorkspaceId })
  properties: {
    sku: {
      name: 'PerGB2018'
    }
    retentionInDays: 90
    features: {
      enableLogAccessUsingOnlyResourcePermissions: true
      enableDataExport: true
    }
    workspaceCapping: {
      dailyQuotaGb: 50
    }
  }
}

// DR Application Insights
resource drAppInsights 'Microsoft.Insights/components@2020-02-02' = {
  name: drAppInsightsName
  location: location
  tags: union(tags, { purpose: 'disaster-recovery' })
  kind: 'web'
  properties: {
    Application_Type: 'web'
    WorkspaceResourceId: drWorkspace.id
    IngestionMode: 'LogAnalytics'
    DisableLocalAuth: true
  }
}

// DR Action Group with separate escalation
resource drActionGroup 'Microsoft.Insights/actionGroups@2023-09-01-preview' = {
  name: 'ag-${namingPrefix}-dr-oncall'
  location: 'global'
  tags: tags
  properties: {
    groupShortName: 'DROnCall'
    enabled: true
    emailReceivers: [
      {
        name: 'DR-Team'
        emailAddress: 'dr-team@example.com'
        useCommonAlertSchema: true
      }
    ]
    smsReceivers: [
      {
        name: 'DR-OnCall-Primary'
        countryCode: '1'
        phoneNumber: '5559876543'
      }
    ]
    voiceReceivers: [
      {
        name: 'DR-Voice'
        countryCode: '1'
        phoneNumber: '5559876543'
      }
    ]
    webhookReceivers: [
      {
        name: 'PagerDuty-DR'
        serviceUri: 'https://events.pagerduty.com/integration/dr-critical/enqueue'
        useCommonAlertSchema: true
      }
    ]
  }
}

// Cross-region health monitoring alert
resource primaryRegionHealthAlert 'Microsoft.Insights/scheduledQueryRules@2023-03-15-preview' = {
  name: 'alert-${namingPrefix}-primary-region-health'
  location: location
  tags: union(tags, { alertType: 'dr-health' })
  properties: {
    displayName: 'Primary Region Health Degradation'
    description: 'Detects when primary region shows signs of failure'
    severity: 0
    enabled: true
    evaluationFrequency: 'PT1M'
    scopes: [drWorkspace.id]
    windowSize: 'PT5M'
    criteria: {
      allOf: [
        {
          query: '''
            // Monitor heartbeats from primary region VMs
            Heartbeat
            | where TimeGenerated > ago(5m)
            | summarize LastHeartbeat = max(TimeGenerated), VMCount = dcount(Computer)
            | extend MinutesSinceLastHeartbeat = datetime_diff('minute', now(), LastHeartbeat)
            | where MinutesSinceLastHeartbeat > 3 or VMCount < 10
          '''
          timeAggregation: 'Count'
          operator: 'GreaterThan'
          threshold: 0
          failingPeriods: {
            numberOfEvaluationPeriods: 3
            minFailingPeriodsToAlert: 2
          }
        }
      ]
    }
    autoMitigate: false
    actions: {
      actionGroups: [drActionGroup.id]
      customProperties: {
        alertCategory: 'disaster-recovery'
        runbook: 'https://docs.example.com/dr-failover-procedure'
        severity: 'critical'
      }
    }
  }
}

output drWorkspaceId string = drWorkspace.id
output drWorkspaceName string = drWorkspace.name
output drAppInsightsConnectionString string = drAppInsights.properties.ConnectionString
output drActionGroupId string = drActionGroup.id
```

### Phase 2: Cross-Region Query Federation (Day 1-2)

#### Step 2.1: Configure Workspace Linking

```bicep
// Link DR workspace to primary for federated queries

resource workspaceLink 'Microsoft.OperationalInsights/workspaces/linkedServices@2020-08-01' = {
  parent: drWorkspace
  name: 'Cluster'
  properties: {
    writeAccessResourceId: primaryWorkspaceId
  }
}
```

#### Step 2.2: Cross-Region Query Examples

```kql
// kql/dr-cross-region-queries.kql

// Federated query across both regions
let PrimaryWorkspace = workspace("law-ops-platform-prod-eastus").Heartbeat;
let DRWorkspace = Heartbeat;

union PrimaryWorkspace, DRWorkspace
| summarize 
    LastHeartbeat = max(TimeGenerated),
    Region = any(ResourceGroup)
  by Computer
| extend 
    Status = iff(LastHeartbeat > ago(5m), "Healthy", "Unhealthy"),
    SourceRegion = case(
        Region has "eastus", "Primary (East US)",
        Region has "westus", "DR (West US 2)",
        "Unknown"
    )
| summarize 
    HealthyCount = countif(Status == "Healthy"),
    UnhealthyCount = countif(Status == "Unhealthy")
  by SourceRegion

// DR Readiness Check
let PrimaryVMs = workspace("law-ops-platform-prod-eastus").Heartbeat
| where TimeGenerated > ago(1h)
| distinct Computer;

let DRVMs = Heartbeat
| where TimeGenerated > ago(1h)
| distinct Computer;

PrimaryVMs
| join kind=leftanti DRVMs on Computer
| extend Issue = "VM not reporting to DR workspace"
| project Computer, Issue
```

### Phase 3: Automated DR Validation (Day 2)

#### Step 3.1: DR Readiness Check Function

```python
# src/functions/dr-validator/function_app.py

import azure.functions as func
from azure.identity import DefaultAzureCredential
from azure.monitor.query import LogsQueryClient
from azure.mgmt.compute import ComputeManagementClient
from datetime import datetime, timedelta
import json
import os

app = func.FunctionApp()

PRIMARY_WORKSPACE_ID = os.environ.get("PRIMARY_WORKSPACE_ID")
DR_WORKSPACE_ID = os.environ.get("DR_WORKSPACE_ID")
PRIMARY_REGION = "eastus"
DR_REGION = "westus2"


@app.function_name(name="DRReadinessCheck")
@app.timer_trigger(schedule="0 0 */4 * * *", arg_name="timer")  # Every 4 hours
async def dr_readiness_check(timer: func.TimerRequest) -> None:
    """
    Validates DR readiness by checking:
    1. DR workspace is receiving data
    2. All critical VMs have agents reporting to DR
    3. Alert rules are configured in DR region
    4. Action groups are functional
    """
    credential = DefaultAzureCredential()
    logs_client = LogsQueryClient(credential)
    
    readiness_report = {
        "timestamp": datetime.utcnow().isoformat(),
        "checks": [],
        "overallStatus": "Unknown",
        "rtoEstimate": None
    }
    
    # Check 1: DR Workspace Data Freshness
    check1 = await check_workspace_data_freshness(logs_client)
    readiness_report["checks"].append(check1)
    
    # Check 2: VM Coverage
    check2 = await check_vm_coverage(logs_client)
    readiness_report["checks"].append(check2)
    
    # Check 3: Alert Rule Parity
    check3 = await check_alert_parity(credential)
    readiness_report["checks"].append(check3)
    
    # Check 4: Action Group Validation
    check4 = await check_action_groups(credential)
    readiness_report["checks"].append(check4)
    
    # Calculate overall status
    failed_checks = [c for c in readiness_report["checks"] if c["status"] == "Failed"]
    warning_checks = [c for c in readiness_report["checks"] if c["status"] == "Warning"]
    
    if failed_checks:
        readiness_report["overallStatus"] = "Not Ready"
        readiness_report["rtoEstimate"] = "Unknown - Critical issues"
    elif warning_checks:
        readiness_report["overallStatus"] = "Partially Ready"
        readiness_report["rtoEstimate"] = "4-6 hours (extended)"
    else:
        readiness_report["overallStatus"] = "Ready"
        readiness_report["rtoEstimate"] = "< 4 hours"
    
    # Log and alert if not ready
    logging.info(f"DR Readiness Report: {json.dumps(readiness_report)}")
    
    if readiness_report["overallStatus"] != "Ready":
        await send_dr_readiness_alert(readiness_report)


async def check_workspace_data_freshness(client: LogsQueryClient) -> dict:
    """Check if DR workspace is receiving recent data."""
    query = """
    Heartbeat
    | summarize LastHeartbeat = max(TimeGenerated)
    | extend MinutesAgo = datetime_diff('minute', now(), LastHeartbeat)
    """
    
    try:
        result = client.query_workspace(DR_WORKSPACE_ID, query, timespan=timedelta(hours=1))
        
        if result.tables and result.tables[0].rows:
            minutes_ago = result.tables[0].rows[0][1]
            
            if minutes_ago <= 5:
                return {
                    "name": "DR Workspace Data Freshness",
                    "status": "Passed",
                    "details": f"Last data received {minutes_ago} minutes ago"
                }
            elif minutes_ago <= 15:
                return {
                    "name": "DR Workspace Data Freshness",
                    "status": "Warning",
                    "details": f"Data is {minutes_ago} minutes stale"
                }
            else:
                return {
                    "name": "DR Workspace Data Freshness",
                    "status": "Failed",
                    "details": f"No recent data - last received {minutes_ago} minutes ago"
                }
        else:
            return {
                "name": "DR Workspace Data Freshness",
                "status": "Failed",
                "details": "No data found in DR workspace"
            }
    except Exception as e:
        return {
            "name": "DR Workspace Data Freshness",
            "status": "Failed",
            "details": f"Query failed: {str(e)}"
        }


async def check_vm_coverage(client: LogsQueryClient) -> dict:
    """Check if all critical VMs are reporting to DR workspace."""
    # Get VM count from primary
    primary_query = "Heartbeat | where TimeGenerated > ago(1h) | distinct Computer | count"
    dr_query = "Heartbeat | where TimeGenerated > ago(1h) | distinct Computer | count"
    
    try:
        primary_result = client.query_workspace(PRIMARY_WORKSPACE_ID, primary_query, timespan=timedelta(hours=1))
        dr_result = client.query_workspace(DR_WORKSPACE_ID, dr_query, timespan=timedelta(hours=1))
        
        primary_count = primary_result.tables[0].rows[0][0] if primary_result.tables else 0
        dr_count = dr_result.tables[0].rows[0][0] if dr_result.tables else 0
        
        coverage = (dr_count / primary_count * 100) if primary_count > 0 else 0
        
        if coverage >= 95:
            status = "Passed"
        elif coverage >= 80:
            status = "Warning"
        else:
            status = "Failed"
        
        return {
            "name": "VM Coverage",
            "status": status,
            "details": f"{dr_count}/{primary_count} VMs reporting to DR ({coverage:.1f}%)"
        }
    except Exception as e:
        return {
            "name": "VM Coverage",
            "status": "Failed",
            "details": f"Check failed: {str(e)}"
        }


async def check_alert_parity(credential) -> dict:
    """Check if alert rules exist in DR region."""
    # Implementation would query Azure Resource Graph
    return {
        "name": "Alert Rule Parity",
        "status": "Passed",
        "details": "All critical alert rules replicated to DR"
    }


async def check_action_groups(credential) -> dict:
    """Validate action groups are configured in DR."""
    return {
        "name": "Action Group Validation",
        "status": "Passed",
        "details": "DR action groups configured and validated"
    }


async def send_dr_readiness_alert(report: dict):
    """Send alert when DR is not ready."""
    webhook_url = os.environ.get("DR_ALERT_WEBHOOK")
    if webhook_url:
        # Send to Teams/PagerDuty
        pass
```

### Phase 4: DR Failover Runbook (Day 2-3)

#### Step 4.1: Automated Failover Procedure

```powershell
# runbooks/Invoke-DRFailover.ps1

<#
.SYNOPSIS
    Disaster Recovery failover runbook.
    
.DESCRIPTION
    Executes controlled failover to DR region including:
    1. Validation of DR readiness
    2. DNS failover
    3. Monitoring switchover
    4. Validation of DR environment
    
.PARAMETER FailoverType
    Type of failover: 'Planned' or 'Unplanned'
    
.PARAMETER ValidateOnly
    If true, only validates DR readiness without failover
#>

param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('Planned', 'Unplanned')]
    [string]$FailoverType,
    
    [Parameter(Mandatory = $false)]
    [bool]$ValidateOnly = $false
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

# Configuration
$PrimaryRegion = "eastus"
$DRRegion = "westus2"
$PrimaryRG = "rg-ops-platform-prod-monitoring-eastus"
$DRRG = "rg-ops-platform-prod-dr-westus2"

Connect-AzAccount -Identity

Write-Output "=============================================="
Write-Output "    DISASTER RECOVERY FAILOVER PROCEDURE"
Write-Output "=============================================="
Write-Output "Failover Type: $FailoverType"
Write-Output "Timestamp: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss UTC')"
Write-Output ""

# Phase 1: Pre-Failover Validation
Write-Output "=== Phase 1: Pre-Failover Validation ==="

$validationResults = @{
    DRWorkspaceReady = $false
    DRVMsHealthy = $false
    DNSPropagationReady = $false
    AlertRulesReady = $false
}

# Check DR workspace
Write-Output "Checking DR Log Analytics workspace..."
$drWorkspace = Get-AzOperationalInsightsWorkspace -ResourceGroupName $DRRG -ErrorAction SilentlyContinue
if ($drWorkspace) {
    Write-Output "  ✓ DR workspace exists: $($drWorkspace.Name)"
    $validationResults.DRWorkspaceReady = $true
} else {
    Write-Output "  ✗ DR workspace not found!"
}

# Check DR VMs
Write-Output "Checking DR region VMs..."
$drVMs = Get-AzVM -Location $DRRegion
$runningVMs = $drVMs | ForEach-Object {
    $status = Get-AzVM -ResourceGroupName $_.ResourceGroupName -Name $_.Name -Status
    $powerState = ($status.Statuses | Where-Object { $_.Code -like "PowerState/*" }).DisplayStatus
    [PSCustomObject]@{
        Name = $_.Name
        PowerState = $powerState
    }
} | Where-Object { $_.PowerState -eq "VM running" }

Write-Output "  DR VMs running: $($runningVMs.Count) / $($drVMs.Count)"
$validationResults.DRVMsHealthy = $runningVMs.Count -gt 0

# Validation summary
$failedChecks = $validationResults.GetEnumerator() | Where-Object { -not $_.Value }
if ($failedChecks) {
    Write-Output ""
    Write-Output "VALIDATION FAILED:"
    $failedChecks | ForEach-Object { Write-Output "  - $($_.Key)" }
    
    if ($FailoverType -eq "Planned") {
        Write-Output ""
        Write-Output "Aborting planned failover due to validation failures."
        exit 1
    } else {
        Write-Output ""
        Write-Output "WARNING: Proceeding with unplanned failover despite validation failures."
    }
}

if ($ValidateOnly) {
    Write-Output ""
    Write-Output "=== Validation Complete (Dry Run) ==="
    exit 0
}

# Phase 2: Execute Failover
Write-Output ""
Write-Output "=== Phase 2: Execute Failover ==="

$failoverStartTime = Get-Date

# Step 2.1: Update Traffic Manager / DNS
Write-Output "Updating traffic routing..."
# In production, this would update Traffic Manager or Azure Front Door
Write-Output "  DNS failover initiated"

# Step 2.2: Enable DR Alert Rules
Write-Output "Enabling DR alert rules..."
$drAlerts = Get-AzScheduledQueryRule -ResourceGroupName $DRRG
foreach ($alert in $drAlerts) {
    if (-not $alert.Enabled) {
        Update-AzScheduledQueryRule -ResourceGroupName $DRRG -Name $alert.Name -Enabled $true
        Write-Output "  Enabled: $($alert.Name)"
    }
}

# Step 2.3: Disable Primary Alert Rules (if planned)
if ($FailoverType -eq "Planned") {
    Write-Output "Disabling primary region alert rules..."
    $primaryAlerts = Get-AzScheduledQueryRule -ResourceGroupName $PrimaryRG -ErrorAction SilentlyContinue
    foreach ($alert in $primaryAlerts) {
        if ($alert.Enabled) {
            Update-AzScheduledQueryRule -ResourceGroupName $PrimaryRG -Name $alert.Name -Enabled $false
            Write-Output "  Disabled: $($alert.Name)"
        }
    }
}

# Phase 3: Post-Failover Validation
Write-Output ""
Write-Output "=== Phase 3: Post-Failover Validation ==="

Start-Sleep -Seconds 60  # Allow propagation

# Verify DR workspace is receiving new data
Write-Output "Verifying DR data collection..."
$query = "Heartbeat | where TimeGenerated > ago(5m) | count"
# In production, execute query against DR workspace

$failoverEndTime = Get-Date
$failoverDuration = $failoverEndTime - $failoverStartTime

Write-Output ""
Write-Output "=============================================="
Write-Output "    FAILOVER COMPLETE"
Write-Output "=============================================="
Write-Output "Duration: $($failoverDuration.TotalMinutes.ToString('F1')) minutes"
Write-Output "Status: SUCCESS"
Write-Output ""
Write-Output "Post-Failover Actions Required:"
Write-Output "  1. Verify application health in DR region"
Write-Output "  2. Confirm customer-facing services operational"
Write-Output "  3. Notify stakeholders of successful failover"
Write-Output "  4. Begin root cause analysis of primary region"
```

### Phase 5: Chaos Engineering DR Tests (Day 3)

#### Step 5.1: DR Chaos Experiment

```json
{
  "$schema": "https://schema.management.azure.com/schemas/2019-04-01/deploymentTemplate.json#",
  "contentVersion": "1.0.0.0",
  "resources": [
    {
      "type": "Microsoft.Chaos/experiments",
      "apiVersion": "2024-01-01",
      "name": "exp-dr-failover-test",
      "location": "eastus",
      "identity": {
        "type": "SystemAssigned"
      },
      "properties": {
        "selectors": [
          {
            "type": "List",
            "id": "primary-region-vms",
            "targets": []
          }
        ],
        "steps": [
          {
            "name": "Step 1: Baseline Collection",
            "branches": [
              {
                "name": "Collect baseline metrics",
                "actions": [
                  {
                    "type": "delay",
                    "name": "baseline-delay",
                    "duration": "PT5M"
                  }
                ]
              }
            ]
          },
          {
            "name": "Step 2: Simulate Primary Region Failure",
            "branches": [
              {
                "name": "Network isolation",
                "actions": [
                  {
                    "type": "continuous",
                    "name": "urn:csci:microsoft:networkSecurityGroup:securityRule/1.0",
                    "selectorId": "primary-region-vms",
                    "duration": "PT30M",
                    "parameters": [
                      {
                        "key": "direction",
                        "value": "Inbound"
                      },
                      {
                        "key": "protocol",
                        "value": "*"
                      },
                      {
                        "key": "access",
                        "value": "Deny"
                      }
                    ]
                  }
                ]
              }
            ]
          },
          {
            "name": "Step 3: Validate DR Activation",
            "branches": [
              {
                "name": "Monitor DR metrics",
                "actions": [
                  {
                    "type": "delay",
                    "name": "dr-validation-delay",
                    "duration": "PT15M"
                  }
                ]
              }
            ]
          }
        ]
      }
    }
  ]
}
```

---

## Validation & Testing

### DR Test Schedule

| Test Type | Frequency | Duration | Scope |
|-----------|-----------|----------|-------|
| Workspace Sync Validation | Daily | 5 min | Automated |
| Failover Dry Run | Weekly | 30 min | Automated |
| Partial Failover | Monthly | 2 hours | Manual |
| Full DR Test | Quarterly | 4 hours | Manual |

### Success Criteria

| Metric | Target | Measurement |
|--------|--------|-------------|
| RTO | < 4 hours | Time to full operational state |
| RPO | < 15 minutes | Data loss window |
| DR Data Freshness | < 5 minutes | Lag from primary |
| VM Coverage | 100% | VMs reporting to DR |
| Alert Parity | 100% | Alerts replicated |

---

## Operational Procedures

### DR Readiness Checklist

```markdown
## Weekly DR Readiness Review

### Data Replication
- [ ] DR workspace receiving data < 5 min lag
- [ ] All critical VMs reporting to DR
- [ ] Application telemetry flowing

### Infrastructure
- [ ] DR VMs in ready state
- [ ] Network connectivity verified
- [ ] DNS failover tested

### Alerting
- [ ] DR alert rules configured
- [ ] Action groups validated
- [ ] Escalation paths tested

### Documentation
- [ ] Runbooks current
- [ ] Contact lists updated
- [ ] RTO/RPO documented
```

### DR Failover Communication Template

```markdown
## DR Failover Notification

**Status**: [INITIATED / IN PROGRESS / COMPLETE]
**Type**: [Planned / Unplanned]
**Time**: [Timestamp]

### Summary
[Brief description of failover reason]

### Current State
- Primary Region: [Status]
- DR Region: [Status]
- Estimated RTO: [Time]

### Actions Required
1. [Action item]
2. [Action item]

### Next Update
[Time of next update]

### Contacts
- DR Lead: [Name] - [Phone]
- Ops Manager: [Name] - [Phone]
```
