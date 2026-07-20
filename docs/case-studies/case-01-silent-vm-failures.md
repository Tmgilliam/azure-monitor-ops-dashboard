# Case Study 1: Silent VM Failures During Off-Hours

## Executive Summary

| Attribute | Value |
|-----------|-------|
| **Industry** | Financial Services |
| **Scale** | 450 VMs |
| **Business Impact** | $2.3M trading loss from undetected failure |
| **Root Cause** | No predictive alerting, 15-minute detection gaps |
| **Solution** | AIOps anomaly detection + auto-remediation |
| **Implementation Time** | 2-3 days |

---

## Problem Statement

A trading firm experienced multiple VM failures between 2-6 AM when no operators were on duty. The legacy monitoring system only checked heartbeats every 15 minutes, causing 45-minute detection gaps. A critical pricing engine went down for 3 hours before discovery, resulting in $2.3M in trading losses.

### Symptoms
- VMs failing silently during off-hours
- 15-minute heartbeat intervals masking failures
- No escalation for critical systems
- Manual restart required after discovery

### Business Impact
- $2.3M direct trading loss
- Regulatory scrutiny (market manipulation concerns)
- Customer trust erosion
- SLA penalties

---

## Solution Architecture

```
┌─────────────────────────────────────────────────────────────────────┐
│                     PROACTIVE FAILURE DETECTION                      │
├─────────────────────────────────────────────────────────────────────┤
│                                                                      │
│  ┌──────────┐    ┌──────────────┐    ┌──────────────┐              │
│  │   VMs    │───▶│  Azure       │───▶│  Log         │              │
│  │ (AMA)    │    │  Monitor     │    │  Analytics   │              │
│  └──────────┘    │  Agent       │    └──────┬───────┘              │
│       │          └──────────────┘           │                       │
│       │                                     ▼                       │
│       │          ┌──────────────────────────────────────┐          │
│       │          │         AIOPS DETECTION LAYER         │          │
│       │          │  ┌────────────┐  ┌────────────────┐  │          │
│       │          │  │ Heartbeat  │  │ Anomaly        │  │          │
│       │          │  │ Monitor    │  │ Detection      │  │          │
│       │          │  │ (60 sec)   │  │ (LSTM/Prophet) │  │          │
│       │          │  └─────┬──────┘  └───────┬────────┘  │          │
│       │          └────────┼─────────────────┼───────────┘          │
│       │                   │                 │                       │
│       │                   ▼                 ▼                       │
│       │          ┌──────────────────────────────────────┐          │
│       │          │         ALERT CLASSIFICATION          │          │
│       │          │  Sev0 → P1 → PagerDuty + SMS + Teams │          │
│       │          └─────────────────┬────────────────────┘          │
│       │                            │                                │
│       │                            ▼                                │
│       │          ┌──────────────────────────────────────┐          │
│       │          │         AUTO-REMEDIATION              │          │
│       │          │  1. Diagnose    2. Restart            │          │
│       │          │  3. Validate    4. Escalate if fail   │          │
│       └─────────▶└──────────────────────────────────────┘          │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## Implementation Guide

### Phase 1: Enhanced Heartbeat Monitoring (Day 1)

#### Step 1.1: Deploy High-Frequency Heartbeat DCR

Create a Data Collection Rule with 60-second heartbeat collection:

```bicep
// Add to infra/bicep/modules/monitoring/observability-stack.bicep

resource dcrHeartbeat 'Microsoft.Insights/dataCollectionRules@2023-03-11' = {
  name: 'dcr-${namingPrefix}-heartbeat-critical'
  location: location
  tags: union(tags, { purpose: 'critical-vm-heartbeat' })
  properties: {
    dataCollectionEndpointId: dceVm.id
    dataSources: {
      performanceCounters: [
        {
          name: 'heartbeatCounter'
          streams: ['Microsoft-Perf']
          samplingFrequencyInSeconds: 60
          counterSpecifiers: [
            '\\System\\System Up Time'
          ]
        }
      ]
    }
    destinations: {
      logAnalytics: [
        {
          workspaceResourceId: logAnalyticsWorkspace.id
          name: 'la-heartbeat'
        }
      ]
    }
    dataFlows: [
      {
        streams: ['Microsoft-Perf']
        destinations: ['la-heartbeat']
      }
    ]
  }
}
```

#### Step 1.2: Create Critical VM Heartbeat Alert

```bicep
resource criticalVmHeartbeatAlert 'Microsoft.Insights/scheduledQueryRules@2023-03-15-preview' = {
  name: 'alert-${namingPrefix}-critical-vm-heartbeat'
  location: location
  tags: union(tags, { alertType: 'heartbeat-critical', tier: 'tier1' })
  properties: {
    displayName: 'Critical VM Heartbeat Lost'
    description: 'Detects when critical VMs stop sending heartbeats for 2+ minutes'
    severity: 0
    enabled: true
    evaluationFrequency: 'PT1M'
    scopes: [logAnalyticsWorkspace.id]
    windowSize: 'PT5M'
    criteria: {
      allOf: [
        {
          query: '''
            Heartbeat
            | where Tags has "critical" or Tags has "tier1"
            | summarize LastHeartbeat = max(TimeGenerated) by Computer, ResourceId
            | where LastHeartbeat < ago(2m)
            | project Computer, ResourceId, LastHeartbeat, MinutesSinceHeartbeat = datetime_diff('minute', now(), LastHeartbeat)
          '''
          timeAggregation: 'Count'
          dimensions: [
            { name: 'Computer', operator: 'Include', values: ['*'] }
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
      actionGroups: [criticalActionGroup.id]
      customProperties: {
        runbook: 'Invoke-CriticalVmDiagnostics'
        autoRemediate: 'true'
        escalationMinutes: '5'
      }
    }
  }
}
```

### Phase 2: AIOps Anomaly Detection (Day 2)

#### Step 2.1: Deploy Pre-Failure Pattern Detection

Add KQL query for detecting degradation patterns before failure:

```kql
// Save to kql/pre-failure-detection.kql

// Detect VMs showing signs of impending failure
let LookbackPeriod = 30m;
let AnomalyThreshold = 2.5; // Standard deviations

Perf
| where TimeGenerated > ago(LookbackPeriod)
| where ObjectName == "Processor Information" and CounterName == "% Processor Time"
| where InstanceName == "_Total"
| summarize 
    AvgCPU = avg(CounterValue),
    MaxCPU = max(CounterValue),
    StdDevCPU = stdev(CounterValue),
    Samples = count()
  by Computer, bin(TimeGenerated, 5m)
| extend 
    Baseline = avg(AvgCPU) over (partition by Computer order by TimeGenerated rows between 6 preceding and current row),
    BaselineStdDev = stdev(AvgCPU) over (partition by Computer order by TimeGenerated rows between 6 preceding and current row)
| extend 
    ZScore = (AvgCPU - Baseline) / BaselineStdDev,
    IsAnomaly = abs((AvgCPU - Baseline) / BaselineStdDev) > AnomalyThreshold
| where IsAnomaly == true
| extend AlertContext = bag_pack(
    "computer", Computer,
    "currentCpu", round(AvgCPU, 2),
    "baseline", round(Baseline, 2),
    "zScore", round(ZScore, 2),
    "severity", iff(ZScore > 3, "Critical", "Warning")
  )
| project TimeGenerated, Computer, AvgCPU, Baseline, ZScore, AlertContext
```

#### Step 2.2: Configure ML Pipeline Integration

Update the AIOps ML pipeline for real-time scoring:

```yaml
# Update aiops/anomaly-detection/ml-pipeline.yaml

inference:
  schedule: "*/5 * * * *"  # Every 5 minutes for critical detection
  
  real_time_scoring:
    enabled: true
    endpoint: "https://ml-ops-platform-prod.azureml.net/score"
    timeout_seconds: 30
    
  failure_prediction:
    enabled: true
    models:
      - name: vm-failure-predictor
        type: gradient_boosting_classifier
        features:
          - cpu_trend_5m
          - memory_trend_5m
          - disk_io_trend_5m
          - error_rate_trend
          - heartbeat_variance
        prediction_horizon_minutes: 30
        confidence_threshold: 0.85
```

### Phase 3: Auto-Remediation (Day 2-3)

#### Step 3.1: Create VM Restart Runbook

```powershell
# Save to runbooks/Invoke-CriticalVmRestart.ps1

<#
.SYNOPSIS
    Auto-remediation runbook for critical VM failures.
    
.DESCRIPTION
    This runbook performs diagnostics and restart for critical VMs
    that have stopped responding. Includes pre-restart diagnostics,
    graceful restart attempt, and post-restart validation.
    
.PARAMETER ResourceId
    The Azure Resource ID of the VM to remediate.
    
.PARAMETER AlertContext
    JSON string containing alert context from Azure Monitor.
#>

param(
    [Parameter(Mandatory = $true)]
    [string]$ResourceId,
    
    [Parameter(Mandatory = $false)]
    [string]$AlertContext
)

$ErrorActionPreference = "Stop"

# Connect using managed identity
Connect-AzAccount -Identity

# Parse resource ID
$resourceParts = $ResourceId -split '/'
$subscriptionId = $resourceParts[2]
$resourceGroupName = $resourceParts[4]
$vmName = $resourceParts[8]

Write-Output "=== CRITICAL VM REMEDIATION ==="
Write-Output "VM: $vmName"
Write-Output "Resource Group: $resourceGroupName"
Write-Output "Timestamp: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss UTC')"
Write-Output ""

# Set context
Set-AzContext -SubscriptionId $subscriptionId

# Phase 1: Diagnostics
Write-Output "--- Phase 1: Pre-Restart Diagnostics ---"

$vm = Get-AzVM -ResourceGroupName $resourceGroupName -Name $vmName -Status
$powerState = ($vm.Statuses | Where-Object { $_.Code -like "PowerState/*" }).DisplayStatus

Write-Output "Current Power State: $powerState"

if ($powerState -eq "VM running") {
    Write-Output "VM appears running. Checking responsiveness..."
    
    # Check if VM is responsive via Run Command
    try {
        $result = Invoke-AzVMRunCommand -ResourceGroupName $resourceGroupName -VMName $vmName `
            -CommandId 'RunPowerShellScript' `
            -ScriptString 'Get-Date; Get-Process | Measure-Object | Select-Object -ExpandProperty Count' `
            -TimeoutInSecond 60
        
        Write-Output "VM is responsive. Process count: $($result.Value[0].Message)"
        Write-Output "No restart required - VM recovered."
        exit 0
    }
    catch {
        Write-Output "VM not responsive to Run Command. Proceeding with restart."
    }
}

# Phase 2: Graceful Restart
Write-Output ""
Write-Output "--- Phase 2: Graceful Restart ---"

try {
    Write-Output "Initiating graceful restart..."
    Restart-AzVM -ResourceGroupName $resourceGroupName -Name $vmName -NoWait
    
    # Wait for restart to complete
    $maxWaitMinutes = 5
    $waited = 0
    
    do {
        Start-Sleep -Seconds 30
        $waited += 0.5
        $vm = Get-AzVM -ResourceGroupName $resourceGroupName -Name $vmName -Status
        $powerState = ($vm.Statuses | Where-Object { $_.Code -like "PowerState/*" }).DisplayStatus
        Write-Output "  [$waited min] Power State: $powerState"
    } while ($powerState -ne "VM running" -and $waited -lt $maxWaitMinutes)
    
    if ($powerState -ne "VM running") {
        throw "VM did not return to running state within $maxWaitMinutes minutes"
    }
}
catch {
    Write-Output "Graceful restart failed: $_"
    Write-Output "Attempting forced restart..."
    
    Stop-AzVM -ResourceGroupName $resourceGroupName -Name $vmName -Force -NoWait
    Start-Sleep -Seconds 60
    Start-AzVM -ResourceGroupName $resourceGroupName -Name $vmName -NoWait
    Start-Sleep -Seconds 120
}

# Phase 3: Post-Restart Validation
Write-Output ""
Write-Output "--- Phase 3: Post-Restart Validation ---"

Start-Sleep -Seconds 60  # Allow services to start

try {
    $result = Invoke-AzVMRunCommand -ResourceGroupName $resourceGroupName -VMName $vmName `
        -CommandId 'RunPowerShellScript' `
        -ScriptString @'
            $services = Get-Service | Where-Object { $_.StartType -eq 'Automatic' -and $_.Status -ne 'Running' }
            if ($services.Count -gt 0) {
                Write-Output "WARNING: $($services.Count) auto-start services not running:"
                $services | ForEach-Object { Write-Output "  - $($_.Name)" }
            } else {
                Write-Output "All auto-start services running."
            }
            Write-Output "Uptime: $((Get-Date) - (Get-CimInstance Win32_OperatingSystem).LastBootUpTime)"
'@ `
        -TimeoutInSecond 120
    
    Write-Output $result.Value[0].Message
    Write-Output ""
    Write-Output "=== REMEDIATION SUCCESSFUL ==="
}
catch {
    Write-Output "Post-restart validation failed: $_"
    Write-Output ""
    Write-Output "=== REMEDIATION REQUIRES MANUAL INTERVENTION ==="
    Write-Output "Escalating to on-call team..."
    
    # Trigger escalation webhook
    $escalationPayload = @{
        vmName = $vmName
        resourceGroup = $resourceGroupName
        timestamp = (Get-Date -Format 'o')
        reason = "Auto-remediation failed"
        error = $_.ToString()
    } | ConvertTo-Json
    
    # Log for escalation (actual webhook would be configured in Action Group)
    Write-Output "Escalation payload: $escalationPayload"
    exit 1
}
```

#### Step 3.2: Configure Alert-Triggered Automation

```bicep
// Add webhook receiver to action group for runbook trigger

resource criticalActionGroup 'Microsoft.Insights/actionGroups@2023-09-01-preview' = {
  name: 'ag-${namingPrefix}-critical-oncall'
  location: 'global'
  tags: tags
  properties: {
    groupShortName: 'CritOnCall'
    enabled: true
    automationRunbookReceivers: [
      {
        name: 'CriticalVmRestart'
        automationAccountId: automationAccount.id
        runbookName: 'Invoke-CriticalVmRestart'
        webhookResourceId: '${automationAccount.id}/webhooks/critical-vm-restart'
        isGlobalRunbook: false
        useCommonAlertSchema: true
      }
    ]
    emailReceivers: [
      {
        name: 'CriticalOpsTeam'
        emailAddress: 'critical-alerts@example.com'
        useCommonAlertSchema: true
      }
    ]
    smsReceivers: [
      {
        name: 'OnCallPrimary'
        countryCode: '1'
        phoneNumber: '5551234567'
      }
    ]
    voiceReceivers: [
      {
        name: 'OnCallVoice'
        countryCode: '1'
        phoneNumber: '5551234567'
      }
    ]
  }
}
```

---

## Validation & Testing

### Test Scenario 1: Simulated Heartbeat Loss

```powershell
# Simulate heartbeat loss by stopping Azure Monitor Agent
Invoke-AzVMRunCommand -ResourceGroupName "rg-test" -VMName "vm-test-critical" `
    -CommandId 'RunPowerShellScript' `
    -ScriptString 'Stop-Service AzureMonitorAgent -Force'

# Expected: Alert triggers within 2-3 minutes
# Expected: Auto-remediation attempts agent restart
```

### Test Scenario 2: VM Unresponsiveness

```powershell
# Simulate CPU saturation causing unresponsiveness
Invoke-AzVMRunCommand -ResourceGroupName "rg-test" -VMName "vm-test-critical" `
    -CommandId 'RunPowerShellScript' `
    -ScriptString @'
        # Create CPU stress (will trigger anomaly detection)
        $cores = (Get-WmiObject Win32_Processor).NumberOfLogicalProcessors
        1..$cores | ForEach-Object {
            Start-Job -ScriptBlock {
                $result = 1
                foreach ($i in 1..1000000000) { $result = $result * $i }
            }
        }
'@
```

### Success Criteria

| Metric | Target | Measurement |
|--------|--------|-------------|
| Detection Time | < 3 minutes | Time from failure to alert |
| Auto-Remediation Success | > 90% | Successful restarts / total attempts |
| False Positive Rate | < 5% | False alerts / total alerts |
| MTTR | < 10 minutes | Mean time to recovery |

---

## Operational Runbook

### On-Call Response Procedure

```
┌─────────────────────────────────────────────────────────────────┐
│                    CRITICAL VM FAILURE RESPONSE                  │
├─────────────────────────────────────────────────────────────────┤
│                                                                  │
│  1. ALERT RECEIVED (Auto-classification: P1)                    │
│     └─▶ PagerDuty notification sent                             │
│     └─▶ SMS sent to on-call                                     │
│     └─▶ Teams channel notified                                  │
│                                                                  │
│  2. AUTO-REMEDIATION TRIGGERED (0-2 min)                        │
│     └─▶ Runbook: Invoke-CriticalVmRestart                       │
│     └─▶ Diagnostics collected                                   │
│     └─▶ Restart attempted                                       │
│                                                                  │
│  3. IF AUTO-REMEDIATION SUCCEEDS:                               │
│     └─▶ Alert auto-resolved                                     │
│     └─▶ Incident logged for review                              │
│                                                                  │
│  4. IF AUTO-REMEDIATION FAILS (5 min):                          │
│     └─▶ Voice call to on-call                                   │
│     └─▶ Escalation to secondary on-call                         │
│     └─▶ Bridge call initiated                                   │
│                                                                  │
│  5. MANUAL INTERVENTION STEPS:                                  │
│     a. Access VM via Azure Bastion                              │
│     b. Check boot diagnostics                                   │
│     c. Review serial console                                    │
│     d. If unrecoverable: Failover to standby                    │
│                                                                  │
└─────────────────────────────────────────────────────────────────┘
```

---

## Cost Analysis

| Component | Monthly Cost (450 VMs) |
|-----------|----------------------|
| Log Analytics (60-sec sampling) | ~$2,400 |
| Alert Rules (5 critical rules) | ~$50 |
| Automation Account | ~$100 |
| Action Groups (SMS/Voice) | ~$200 |
| **Total** | **~$2,750/month** |

**ROI**: Single prevented incident ($2.3M) = 836 months of monitoring costs

---

## Next Steps

1. [ ] Tag critical VMs with `tier: critical` and `tier: tier1`
2. [ ] Deploy enhanced heartbeat DCR
3. [ ] Configure critical alert rules
4. [ ] Test auto-remediation runbook
5. [ ] Validate escalation chain
6. [ ] Document in ops wiki
