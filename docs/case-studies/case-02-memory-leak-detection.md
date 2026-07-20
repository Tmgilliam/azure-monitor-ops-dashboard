# Case Study 2: Memory Leak Detection

## Executive Summary

| Attribute | Value |
|-----------|-------|
| **Industry** | Healthcare SaaS |
| **Scale** | 280 VMs |
| **Business Impact** | Weekly crashes, HIPAA audit concerns |
| **Root Cause** | Gradual memory consumption from weekly batch job |
| **Solution** | Pattern-based anomaly detection + proactive alerting |
| **Implementation Time** | 1-2 days |

---

## Problem Statement

A patient records application experienced weekly crashes every Thursday afternoon. Operations team spent 6 months chasing "random" failures. Each crash required 20-minute manual restart, violating SLA and triggering HIPAA audit concerns.

### Symptoms
- Application crashes every Thursday between 2-4 PM
- Memory usage gradually increases over 7-day cycle
- No correlation found with deployment schedule
- Manual restart required after each crash

### Business Impact
- 6 months of investigation time wasted
- Weekly 20-minute outages (52 hours/year)
- HIPAA compliance concerns
- Patient data access disruptions

---

## Solution Architecture

```
┌─────────────────────────────────────────────────────────────────────┐
│                    MEMORY LEAK DETECTION SYSTEM                      │
├─────────────────────────────────────────────────────────────────────┤
│                                                                      │
│  ┌─────────────┐                                                    │
│  │ Application │                                                    │
│  │    VMs      │                                                    │
│  └──────┬──────┘                                                    │
│         │ Memory Metrics (60-sec)                                   │
│         ▼                                                           │
│  ┌─────────────────────────────────────────────────────────────┐   │
│  │                    LOG ANALYTICS                             │   │
│  │  ┌─────────────────────────────────────────────────────┐    │   │
│  │  │ Perf | Memory | % Committed Bytes In Use            │    │   │
│  │  └─────────────────────────────────────────────────────┘    │   │
│  └──────────────────────────┬──────────────────────────────────┘   │
│                             │                                       │
│         ┌───────────────────┼───────────────────┐                  │
│         ▼                   ▼                   ▼                  │
│  ┌─────────────┐   ┌─────────────────┐   ┌─────────────────┐      │
│  │ Consecutive │   │ Trend Analysis  │   │ Threshold       │      │
│  │ Increase    │   │ (6-hour window) │   │ Prediction      │      │
│  │ Detection   │   │                 │   │                 │      │
│  └──────┬──────┘   └────────┬────────┘   └────────┬────────┘      │
│         │                   │                     │                │
│         └───────────────────┼─────────────────────┘                │
│                             ▼                                       │
│                    ┌─────────────────┐                             │
│                    │  PROACTIVE      │                             │
│                    │  ALERT          │                             │
│                    │  (6 hours       │                             │
│                    │   before crash) │                             │
│                    └────────┬────────┘                             │
│                             │                                       │
│         ┌───────────────────┼───────────────────┐                  │
│         ▼                   ▼                   ▼                  │
│  ┌─────────────┐   ┌─────────────────┐   ┌─────────────────┐      │
│  │ Notify Ops  │   │ Schedule        │   │ Auto-Restart    │      │
│  │ Team        │   │ Maintenance     │   │ (if approved)   │      │
│  │             │   │ Window          │   │                 │      │
│  └─────────────┘   └─────────────────┘   └─────────────────┘      │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## Implementation Guide

### Phase 1: Memory Trend Data Collection (Day 1)

#### Step 1.1: Enhanced Memory Performance Counters

```bicep
// Add to DCR for application VMs

resource dcrMemoryTrend 'Microsoft.Insights/dataCollectionRules@2023-03-11' = {
  name: 'dcr-${namingPrefix}-memory-trend'
  location: location
  tags: union(tags, { purpose: 'memory-leak-detection' })
  properties: {
    dataCollectionEndpointId: dceVm.id
    dataSources: {
      performanceCounters: [
        {
          name: 'memoryCounters'
          streams: ['Microsoft-Perf']
          samplingFrequencyInSeconds: 60
          counterSpecifiers: [
            '\\Memory\\% Committed Bytes In Use'
            '\\Memory\\Available MBytes'
            '\\Memory\\Committed Bytes'
            '\\Memory\\Pool Paged Bytes'
            '\\Memory\\Pool Nonpaged Bytes'
            '\\Memory\\Cache Bytes'
            '\\Process(*)\\Working Set'
            '\\Process(*)\\Private Bytes'
            '\\Process(*)\\Handle Count'
          ]
        }
      ]
    }
    destinations: {
      logAnalytics: [
        {
          workspaceResourceId: logAnalyticsWorkspace.id
          name: 'la-memory'
        }
      ]
    }
    dataFlows: [
      {
        streams: ['Microsoft-Perf']
        destinations: ['la-memory']
      }
    ]
  }
}
```

### Phase 2: Memory Leak Detection Queries (Day 1)

#### Step 2.1: Consecutive Increase Detection

```kql
// Save to kql/memory-leak-detection.kql

// Detect gradual memory consumption patterns
// Alert when 20+ consecutive 15-minute intervals show memory increase

let AnalysisWindow = 6h;
let IntervalMinutes = 15;
let ConsecutiveThreshold = 20;  // 5 hours of continuous increase
let MinimumDelta = 0.5;  // Minimum % increase per interval

Perf
| where TimeGenerated > ago(AnalysisWindow)
| where ObjectName == "Memory" and CounterName == "% Committed Bytes In Use"
| summarize AvgMem = avg(CounterValue) by Computer, bin(TimeGenerated, totimespan(strcat(IntervalMinutes, "m")))
| order by Computer asc, TimeGenerated asc
| serialize
| extend 
    PrevMem = prev(AvgMem, 1),
    PrevComputer = prev(Computer, 1),
    PrevTime = prev(TimeGenerated, 1)
| where Computer == PrevComputer
| extend 
    MemDelta = AvgMem - PrevMem,
    IsIncreasing = iff(AvgMem - PrevMem > MinimumDelta, 1, 0)
| summarize 
    ConsecutiveIncreases = sum(IsIncreasing),
    CurrentMemory = max(AvgMem),
    StartMemory = min(AvgMem),
    TotalIncrease = max(AvgMem) - min(AvgMem),
    AvgIncreaseRate = avg(MemDelta)
  by Computer
| where ConsecutiveIncreases >= ConsecutiveThreshold
| extend 
    PredictedTimeToThreshold = iff(AvgIncreaseRate > 0, (95 - CurrentMemory) / AvgIncreaseRate * IntervalMinutes, 9999),
    Severity = case(
        CurrentMemory > 90, "Critical",
        CurrentMemory > 80, "High",
        CurrentMemory > 70, "Medium",
        "Low"
    )
| project 
    Computer,
    CurrentMemory = round(CurrentMemory, 2),
    TotalIncrease = round(TotalIncrease, 2),
    ConsecutiveIncreases,
    HoursOfIncrease = ConsecutiveIncreases * IntervalMinutes / 60,
    PredictedCrashMinutes = round(PredictedTimeToThreshold, 0),
    Severity,
    RecommendedAction = iff(PredictedTimeToThreshold < 360, "Schedule immediate restart", "Monitor closely")
```

#### Step 2.2: Process-Level Memory Analysis

```kql
// Identify which process is leaking memory

let TargetComputer = "vm-app-server-01";
let AnalysisWindow = 24h;

Perf
| where TimeGenerated > ago(AnalysisWindow)
| where Computer == TargetComputer
| where ObjectName == "Process" and CounterName == "Private Bytes"
| where InstanceName !in ("_Total", "Idle", "System")
| summarize 
    StartMemory = min(CounterValue),
    EndMemory = max(CounterValue),
    AvgMemory = avg(CounterValue)
  by InstanceName, bin(TimeGenerated, 1h)
| summarize 
    MemoryGrowth = max(EndMemory) - min(StartMemory),
    PeakMemory = max(EndMemory),
    GrowthRate = (max(EndMemory) - min(StartMemory)) / datetime_diff('hour', max(TimeGenerated), min(TimeGenerated))
  by InstanceName
| where MemoryGrowth > 100000000  // > 100 MB growth
| order by MemoryGrowth desc
| take 10
| extend 
    MemoryGrowthMB = round(MemoryGrowth / 1048576, 2),
    PeakMemoryMB = round(PeakMemory / 1048576, 2),
    GrowthRateMBPerHour = round(GrowthRate / 1048576, 2)
```

### Phase 3: Alert Configuration (Day 1-2)

#### Step 3.1: Memory Leak Alert Rule

```bicep
resource memoryLeakAlert 'Microsoft.Insights/scheduledQueryRules@2023-03-15-preview' = {
  name: 'alert-${namingPrefix}-memory-leak-pattern'
  location: location
  tags: union(tags, { alertType: 'memory-leak', category: 'application-health' })
  properties: {
    displayName: 'Memory Leak Pattern Detected'
    description: 'Detects gradual memory consumption indicating a memory leak'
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
      actionGroups: [actionGroup.id]
      customProperties: {
        alertCategory: 'application-health'
        recommendedAction: 'Schedule application restart during maintenance window'
        runbook: 'Invoke-MemoryLeakRemediation'
        autoRemediate: 'false'
      }
    }
  }
}
```

#### Step 3.2: Predictive Crash Alert

```bicep
resource predictiveCrashAlert 'Microsoft.Insights/scheduledQueryRules@2023-03-15-preview' = {
  name: 'alert-${namingPrefix}-memory-crash-prediction'
  location: location
  tags: union(tags, { alertType: 'predictive', category: 'application-health' })
  properties: {
    displayName: 'Memory Exhaustion Predicted Within 6 Hours'
    description: 'Current memory growth rate will cause exhaustion within 6 hours'
    severity: 1
    enabled: true
    evaluationFrequency: 'PT30M'
    scopes: [logAnalyticsWorkspace.id]
    windowSize: 'PT6H'
    criteria: {
      allOf: [
        {
          query: '''
            Perf
            | where ObjectName == "Memory" and CounterName == "% Committed Bytes In Use"
            | summarize AvgMem = avg(CounterValue) by Computer, bin(TimeGenerated, 30m)
            | order by Computer, TimeGenerated asc
            | serialize
            | extend PrevMem = prev(AvgMem, 1), PrevComputer = prev(Computer, 1)
            | where Computer == PrevComputer
            | extend MemDelta = AvgMem - PrevMem
            | summarize 
                CurrentMem = max(AvgMem),
                AvgGrowthRate = avg(MemDelta)
              by Computer
            | where AvgGrowthRate > 0
            | extend MinutesToCrash = (95 - CurrentMem) / AvgGrowthRate * 30
            | where MinutesToCrash > 0 and MinutesToCrash < 360
            | extend HoursToCrash = round(MinutesToCrash / 60, 1)
          '''
          timeAggregation: 'Count'
          dimensions: [
            { name: 'Computer', operator: 'Include', values: ['*'] }
            { name: 'HoursToCrash', operator: 'Include', values: ['*'] }
          ]
          operator: 'GreaterThan'
          threshold: 0
          failingPeriods: {
            numberOfEvaluationPeriods: 2
            minFailingPeriodsToAlert: 2
          }
        }
      ]
    }
    autoMitigate: false
    actions: {
      actionGroups: [actionGroup.id]
      customProperties: {
        alertCategory: 'predictive'
        urgency: 'high'
        recommendedAction: 'Immediate: Schedule graceful restart within predicted timeframe'
      }
    }
  }
}
```

### Phase 4: Remediation Runbook (Day 2)

#### Step 4.1: Memory Leak Remediation Runbook

```powershell
# Save to runbooks/Invoke-MemoryLeakRemediation.ps1

<#
.SYNOPSIS
    Remediation runbook for memory leak detection.
    
.DESCRIPTION
    Performs graceful application restart with proper service drain,
    memory dump collection for analysis, and validation.
#>

param(
    [Parameter(Mandatory = $true)]
    [string]$ResourceId,
    
    [Parameter(Mandatory = $false)]
    [bool]$CollectMemoryDump = $true,
    
    [Parameter(Mandatory = $false)]
    [string]$MaintenanceWindowStart = "",
    
    [Parameter(Mandatory = $false)]
    [int]$DrainTimeoutMinutes = 5
)

$ErrorActionPreference = "Stop"
Connect-AzAccount -Identity

# Parse resource ID
$resourceParts = $ResourceId -split '/'
$subscriptionId = $resourceParts[2]
$resourceGroupName = $resourceParts[4]
$vmName = $resourceParts[8]

Set-AzContext -SubscriptionId $subscriptionId

Write-Output "=== MEMORY LEAK REMEDIATION ==="
Write-Output "VM: $vmName"
Write-Output "Timestamp: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss UTC')"

# Phase 1: Pre-remediation diagnostics
Write-Output ""
Write-Output "--- Phase 1: Collecting Diagnostics ---"

$diagnosticsScript = @'
$processes = Get-Process | Sort-Object WorkingSet64 -Descending | Select-Object -First 10 Name, @{N='MemoryMB';E={[math]::Round($_.WorkingSet64/1MB,2)}}, HandleCount
Write-Output "Top Memory Consumers:"
$processes | Format-Table -AutoSize | Out-String

$memInfo = Get-CimInstance Win32_OperatingSystem | Select-Object @{N='TotalMemGB';E={[math]::Round($_.TotalVisibleMemorySize/1MB,2)}}, @{N='FreeMemGB';E={[math]::Round($_.FreePhysicalMemory/1MB,2)}}, @{N='UsedPercent';E={[math]::Round((1-$_.FreePhysicalMemory/$_.TotalVisibleMemorySize)*100,2)}}
Write-Output "System Memory:"
$memInfo | Format-List | Out-String
'@

$result = Invoke-AzVMRunCommand -ResourceGroupName $resourceGroupName -VMName $vmName `
    -CommandId 'RunPowerShellScript' -ScriptString $diagnosticsScript
Write-Output $result.Value[0].Message

# Phase 2: Collect memory dump (optional)
if ($CollectMemoryDump) {
    Write-Output ""
    Write-Output "--- Phase 2: Collecting Memory Dump ---"
    
    $dumpScript = @'
$dumpPath = "C:\MemoryDumps"
if (!(Test-Path $dumpPath)) { New-Item -ItemType Directory -Path $dumpPath -Force }

# Find the process with highest memory (likely the leaking one)
$targetProcess = Get-Process | Where-Object { $_.ProcessName -notin @('System','Idle','svchost') } | Sort-Object WorkingSet64 -Descending | Select-Object -First 1

if ($targetProcess) {
    $dumpFile = Join-Path $dumpPath "$($targetProcess.ProcessName)_$(Get-Date -Format 'yyyyMMdd_HHmmss').dmp"
    
    # Use procdump if available, otherwise skip
    $procdump = "C:\Tools\procdump.exe"
    if (Test-Path $procdump) {
        & $procdump -ma $targetProcess.Id $dumpFile -accepteula
        Write-Output "Memory dump saved: $dumpFile"
    } else {
        Write-Output "Procdump not available - skipping memory dump"
    }
}
'@
    
    try {
        $result = Invoke-AzVMRunCommand -ResourceGroupName $resourceGroupName -VMName $vmName `
            -CommandId 'RunPowerShellScript' -ScriptString $dumpScript -TimeoutInSecond 300
        Write-Output $result.Value[0].Message
    }
    catch {
        Write-Output "Memory dump collection failed (non-critical): $_"
    }
}

# Phase 3: Graceful service drain
Write-Output ""
Write-Output "--- Phase 3: Graceful Service Drain ---"

$drainScript = @'
param($DrainTimeout)

# Signal application to stop accepting new requests
# This is application-specific - adjust for your app
$appServices = @("PatientRecordsService", "w3svc")

foreach ($svc in $appServices) {
    $service = Get-Service -Name $svc -ErrorAction SilentlyContinue
    if ($service -and $service.Status -eq 'Running') {
        Write-Output "Draining service: $svc"
        # Application-specific drain logic here
        # Example: Call health endpoint to initiate drain
    }
}

Write-Output "Waiting $DrainTimeout minutes for connections to drain..."
Start-Sleep -Seconds ($DrainTimeout * 60)
Write-Output "Drain complete"
'@

$result = Invoke-AzVMRunCommand -ResourceGroupName $resourceGroupName -VMName $vmName `
    -CommandId 'RunPowerShellScript' -ScriptString $drainScript `
    -Parameter @{DrainTimeout = $DrainTimeoutMinutes}
Write-Output $result.Value[0].Message

# Phase 4: Restart services
Write-Output ""
Write-Output "--- Phase 4: Restarting Services ---"

$restartScript = @'
$appServices = @("PatientRecordsService", "w3svc")

foreach ($svc in $appServices) {
    $service = Get-Service -Name $svc -ErrorAction SilentlyContinue
    if ($service) {
        Write-Output "Restarting: $svc"
        Restart-Service -Name $svc -Force
        Start-Sleep -Seconds 10
        $service = Get-Service -Name $svc
        Write-Output "  Status: $($service.Status)"
    }
}
'@

$result = Invoke-AzVMRunCommand -ResourceGroupName $resourceGroupName -VMName $vmName `
    -CommandId 'RunPowerShellScript' -ScriptString $restartScript
Write-Output $result.Value[0].Message

# Phase 5: Validation
Write-Output ""
Write-Output "--- Phase 5: Post-Restart Validation ---"

Start-Sleep -Seconds 30

$validationScript = @'
$memInfo = Get-CimInstance Win32_OperatingSystem
$usedPercent = [math]::Round((1-$memInfo.FreePhysicalMemory/$memInfo.TotalVisibleMemorySize)*100,2)

Write-Output "Memory after restart: $usedPercent%"

# Check if application is responding
try {
    $response = Invoke-WebRequest -Uri "http://localhost/health" -TimeoutSec 10 -UseBasicParsing
    Write-Output "Application health check: $($response.StatusCode)"
} catch {
    Write-Output "Application health check failed: $_"
}
'@

$result = Invoke-AzVMRunCommand -ResourceGroupName $resourceGroupName -VMName $vmName `
    -CommandId 'RunPowerShellScript' -ScriptString $validationScript
Write-Output $result.Value[0].Message

Write-Output ""
Write-Output "=== REMEDIATION COMPLETE ==="
```

---

## Validation & Testing

### Test Scenario: Simulated Memory Leak

```powershell
# Simulate gradual memory consumption
Invoke-AzVMRunCommand -ResourceGroupName "rg-test" -VMName "vm-test-app" `
    -CommandId 'RunPowerShellScript' `
    -ScriptString @'
        # Allocate memory gradually over time
        $memoryHog = New-Object System.Collections.ArrayList
        
        for ($i = 0; $i -lt 100; $i++) {
            # Allocate 50MB chunks
            $chunk = New-Object byte[] (50 * 1024 * 1024)
            [void]$memoryHog.Add($chunk)
            
            Write-Output "Allocated $((($i + 1) * 50))MB - Total: $([math]::Round((Get-Process -Id $PID).WorkingSet64/1MB))MB"
            Start-Sleep -Seconds 180  # 3 minutes between allocations
        }
'@
```

### Success Criteria

| Metric | Target | Measurement |
|--------|--------|-------------|
| Pattern Detection | 100% | All memory leaks detected |
| Prediction Accuracy | ±30 min | Actual vs predicted crash time |
| False Positive Rate | < 3% | False alerts / total |
| Remediation Success | > 95% | Successful restarts |

---

## Monitoring Dashboard

### Workbook: Memory Trend Analysis

```json
{
  "name": "Memory Leak Detection",
  "panels": [
    {
      "title": "7-Day Memory Trend by VM",
      "query": "Perf | where ObjectName == 'Memory' | summarize avg(CounterValue) by Computer, bin(TimeGenerated, 1h)"
    },
    {
      "title": "VMs with Memory Leak Patterns",
      "query": "// Memory leak detection query"
    },
    {
      "title": "Predicted Time to Threshold",
      "query": "// Prediction query"
    },
    {
      "title": "Top Memory Consuming Processes",
      "query": "// Process-level query"
    }
  ]
}
```

---

## Root Cause Analysis Template

After remediation, document the leak source:

```markdown
## Memory Leak RCA - [Date]

### Affected System
- VM: [name]
- Application: [name]
- Process: [name]

### Timeline
- First detected: [timestamp]
- Alert triggered: [timestamp]
- Remediation: [timestamp]
- Root cause identified: [timestamp]

### Root Cause
[Description of the memory leak source]

### Evidence
- Memory dump analysis: [findings]
- Code review: [findings]
- Pattern: [description]

### Fix
- PR: [link]
- Deployed: [date]

### Prevention
- [ ] Code review for object disposal
- [ ] Unit tests for memory usage
- [ ] Load testing validation
```
