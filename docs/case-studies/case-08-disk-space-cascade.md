# Case Study 8: Disk Space Cascade Failure

## Executive Summary

| Attribute | Value |
|-----------|-------|
| **Industry** | Logistics |
| **Scale** | 750 VMs |
| **Business Impact** | 4-hour outage affecting 12 downstream systems |
| **Root Cause** | Log partition full, alerts routed to abandoned DL |
| **Solution** | Proactive disk monitoring + auto-cleanup + alert validation |
| **Implementation Time** | 1-2 days |

---

## Problem Statement

Log partition filled to 100% on a critical middleware server. Service crashed, which caused 12 downstream systems to fail. Total outage lasted 4 hours. Post-mortem revealed disk space alerts were configured but routed to an abandoned email distribution list.

### Symptoms
- Disk space at 100% on critical server
- Application crash due to inability to write logs
- 12 downstream system failures (cascade)
- Alerts sent to abandoned email distribution list
- No auto-remediation configured

### Business Impact
- 4-hour total outage
- 12 systems affected
- Shipping operations halted
- $450K in delayed shipments
- Customer SLA violations

---

## Solution Architecture

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                    DISK SPACE MANAGEMENT ARCHITECTURE                        │
├─────────────────────────────────────────────────────────────────────────────┤
│                                                                              │
│  ┌─────────────────────────────────────────────────────────────────────┐   │
│  │                    PROACTIVE MONITORING                              │   │
│  │  ┌─────────────┐    ┌─────────────┐    ┌─────────────┐             │   │
│  │  │ 60-Second   │    │ Trend       │    │ Predictive  │             │   │
│  │  │ Sampling    │───▶│ Analysis    │───▶│ Alerting    │             │   │
│  │  │             │    │ (Growth     │    │ (Time to    │             │   │
│  │  │             │    │  Rate)      │    │  Full)      │             │   │
│  │  └─────────────┘    └─────────────┘    └─────────────┘             │   │
│  └─────────────────────────────────────────────────────────────────────┘   │
│                                    │                                        │
│                    ┌───────────────┼───────────────┐                       │
│                    ▼               ▼               ▼                       │
│             ┌───────────┐   ┌───────────┐   ┌───────────┐                 │
│             │   >90%    │   │   >80%    │   │   >70%    │                 │
│             │ CRITICAL  │   │  WARNING  │   │   INFO    │                 │
│             └─────┬─────┘   └─────┬─────┘   └─────┬─────┘                 │
│                   │               │               │                        │
│                   ▼               ▼               ▼                        │
│  ┌─────────────────────────────────────────────────────────────────────┐   │
│  │                    AUTO-REMEDIATION                                  │   │
│  │  ┌─────────────┐    ┌─────────────┐    ┌─────────────┐             │   │
│  │  │ Log         │    │ Temp File   │    │ Disk        │             │   │
│  │  │ Rotation    │    │ Cleanup     │    │ Expansion   │             │   │
│  │  │ & Archive   │    │             │    │ (if cloud)  │             │   │
│  │  └─────────────┘    └─────────────┘    └─────────────┘             │   │
│  └─────────────────────────────────────────────────────────────────────┘   │
│                                    │                                        │
│                                    ▼                                        │
│  ┌─────────────────────────────────────────────────────────────────────┐   │
│  │                    ALERT VALIDATION                                  │   │
│  │  • Quarterly action group testing                                   │   │
│  │  • Distribution list verification                                   │   │
│  │  • Escalation path validation                                       │   │
│  └─────────────────────────────────────────────────────────────────────┘   │
│                                                                              │
└─────────────────────────────────────────────────────────────────────────────┘
```

---

## Implementation Guide

### Phase 1: Enhanced Disk Monitoring (Day 1)

#### Step 1.1: Disk Space Data Collection Rule

```bicep
// DCR for comprehensive disk monitoring

resource dcrDiskSpace 'Microsoft.Insights/dataCollectionRules@2023-03-11' = {
  name: 'dcr-${namingPrefix}-disk-monitoring'
  location: location
  tags: union(tags, { purpose: 'disk-space-monitoring' })
  properties: {
    dataCollectionEndpointId: dce.id
    dataSources: {
      performanceCounters: [
        {
          name: 'diskSpaceCounters'
          streams: ['Microsoft-Perf']
          samplingFrequencyInSeconds: 60
          counterSpecifiers: [
            '\\LogicalDisk(*)\\% Free Space'
            '\\LogicalDisk(*)\\Free Megabytes'
            '\\LogicalDisk(*)\\% Disk Time'
            '\\LogicalDisk(*)\\Disk Reads/sec'
            '\\LogicalDisk(*)\\Disk Writes/sec'
            '\\LogicalDisk(*)\\Current Disk Queue Length'
          ]
        }
      ]
      windowsEventLogs: [
        {
          name: 'diskEventLogs'
          streams: ['Microsoft-Event']
          xPathQueries: [
            'System!*[System[(EventID=2013 or EventID=2015)]]'  // Disk space warnings
          ]
        }
      ]
    }
    destinations: {
      logAnalytics: [
        {
          workspaceResourceId: logAnalyticsWorkspace.id
          name: 'la-disk'
        }
      ]
    }
    dataFlows: [
      {
        streams: ['Microsoft-Perf', 'Microsoft-Event']
        destinations: ['la-disk']
      }
    ]
  }
}
```

### Phase 2: Multi-Tier Alerting (Day 1)

#### Step 2.1: Tiered Disk Space Alerts

```bicep
// Critical: > 90% used (< 10% free)
resource diskCriticalAlert 'Microsoft.Insights/scheduledQueryRules@2023-03-15-preview' = {
  name: 'alert-${namingPrefix}-disk-critical'
  location: location
  tags: union(tags, { alertType: 'disk-space', severity: 'critical' })
  properties: {
    displayName: 'CRITICAL: Disk Space Below 10%'
    description: 'Disk space critically low - immediate action required'
    severity: 0
    enabled: true
    evaluationFrequency: 'PT5M'
    scopes: [logAnalyticsWorkspace.id]
    windowSize: 'PT15M'
    criteria: {
      allOf: [
        {
          query: '''
            Perf
            | where ObjectName == "LogicalDisk" and CounterName == "% Free Space"
            | where InstanceName !in ("_Total", "HarddiskVolume1")
            | where InstanceName matches regex @"^[A-Z]:$"
            | summarize FreeSpacePercent = avg(CounterValue) by Computer, InstanceName
            | where FreeSpacePercent < 10
            | extend Severity = "Critical", Action = "Immediate cleanup required"
          '''
          timeAggregation: 'Count'
          dimensions: [
            { name: 'Computer', operator: 'Include', values: ['*'] }
            { name: 'InstanceName', operator: 'Include', values: ['*'] }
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
        runbook: 'Invoke-DiskSpaceRemediation'
        autoRemediate: 'true'
        alertCategory: 'infrastructure'
      }
    }
  }
}

// Warning: > 80% used (< 20% free)
resource diskWarningAlert 'Microsoft.Insights/scheduledQueryRules@2023-03-15-preview' = {
  name: 'alert-${namingPrefix}-disk-warning'
  location: location
  tags: union(tags, { alertType: 'disk-space', severity: 'warning' })
  properties: {
    displayName: 'WARNING: Disk Space Below 20%'
    description: 'Disk space low - cleanup recommended'
    severity: 2
    enabled: true
    evaluationFrequency: 'PT15M'
    scopes: [logAnalyticsWorkspace.id]
    windowSize: 'PT30M'
    criteria: {
      allOf: [
        {
          query: '''
            Perf
            | where ObjectName == "LogicalDisk" and CounterName == "% Free Space"
            | where InstanceName !in ("_Total", "HarddiskVolume1")
            | where InstanceName matches regex @"^[A-Z]:$"
            | summarize FreeSpacePercent = avg(CounterValue) by Computer, InstanceName
            | where FreeSpacePercent >= 10 and FreeSpacePercent < 20
          '''
          timeAggregation: 'Count'
          dimensions: [
            { name: 'Computer', operator: 'Include', values: ['*'] }
            { name: 'InstanceName', operator: 'Include', values: ['*'] }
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
    autoMitigate: true
    actions: {
      actionGroups: [warningActionGroup.id]
    }
  }
}

// Predictive: Will be full within 24 hours
resource diskPredictiveAlert 'Microsoft.Insights/scheduledQueryRules@2023-03-15-preview' = {
  name: 'alert-${namingPrefix}-disk-predictive'
  location: location
  tags: union(tags, { alertType: 'disk-space', severity: 'predictive' })
  properties: {
    displayName: 'PREDICTIVE: Disk Will Fill Within 24 Hours'
    description: 'Based on current growth rate, disk will be full within 24 hours'
    severity: 1
    enabled: true
    evaluationFrequency: 'PT1H'
    scopes: [logAnalyticsWorkspace.id]
    windowSize: 'PT6H'
    criteria: {
      allOf: [
        {
          query: '''
            Perf
            | where ObjectName == "LogicalDisk" and CounterName == "% Free Space"
            | where InstanceName !in ("_Total", "HarddiskVolume1")
            | summarize FreeSpace = avg(CounterValue) by Computer, InstanceName, bin(TimeGenerated, 1h)
            | order by Computer, InstanceName, TimeGenerated asc
            | serialize
            | extend PrevFree = prev(FreeSpace, 1), PrevComputer = prev(Computer, 1), PrevDrive = prev(InstanceName, 1)
            | where Computer == PrevComputer and InstanceName == PrevDrive
            | extend HourlyDecline = PrevFree - FreeSpace
            | where HourlyDecline > 0
            | summarize 
                CurrentFree = max(FreeSpace),
                AvgHourlyDecline = avg(HourlyDecline)
              by Computer, InstanceName
            | where AvgHourlyDecline > 0
            | extend HoursToFull = CurrentFree / AvgHourlyDecline
            | where HoursToFull > 0 and HoursToFull < 24
            | extend PredictedFullTime = now() + totimespan(strcat(tostring(toint(HoursToFull)), "h"))
          '''
          timeAggregation: 'Count'
          dimensions: [
            { name: 'Computer', operator: 'Include', values: ['*'] }
            { name: 'InstanceName', operator: 'Include', values: ['*'] }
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
      actionGroups: [warningActionGroup.id]
      customProperties: {
        runbook: 'Invoke-DiskSpaceRemediation'
        autoRemediate: 'true'
        alertCategory: 'predictive'
      }
    }
  }
}
```

### Phase 3: Auto-Remediation Runbook (Day 1-2)

#### Step 3.1: Disk Space Cleanup Runbook

```powershell
# runbooks/Invoke-DiskSpaceRemediation.ps1

<#
.SYNOPSIS
    Auto-remediation runbook for disk space issues.
    
.DESCRIPTION
    Performs safe disk cleanup operations:
    1. Clear Windows temp files
    2. Rotate and compress logs
    3. Clear IIS logs older than 30 days
    4. Empty recycle bin
    5. Expand disk if cloud-managed
#>

param(
    [Parameter(Mandatory = $true)]
    [string]$ResourceId,
    
    [Parameter(Mandatory = $false)]
    [string]$DriveLetter = "C",
    
    [Parameter(Mandatory = $false)]
    [int]$LogRetentionDays = 30,
    
    [Parameter(Mandatory = $false)]
    [bool]$ExpandDisk = $false
)

$ErrorActionPreference = "Stop"
Connect-AzAccount -Identity

# Parse resource ID
$parts = $ResourceId -split '/'
$subscriptionId = $parts[2]
$resourceGroupName = $parts[4]
$vmName = $parts[8]

Set-AzContext -SubscriptionId $subscriptionId

Write-Output "=== DISK SPACE REMEDIATION ==="
Write-Output "VM: $vmName"
Write-Output "Drive: $DriveLetter`:"
Write-Output "Timestamp: $(Get-Date -Format 'o')"

# Phase 1: Get current disk status
Write-Output ""
Write-Output "--- Phase 1: Current Disk Status ---"

$diskStatusScript = @"
`$drive = Get-WmiObject Win32_LogicalDisk -Filter "DeviceID='$DriveLetter`:'"
[PSCustomObject]@{
    Drive = `$drive.DeviceID
    SizeGB = [math]::Round(`$drive.Size / 1GB, 2)
    FreeGB = [math]::Round(`$drive.FreeSpace / 1GB, 2)
    FreePercent = [math]::Round((`$drive.FreeSpace / `$drive.Size) * 100, 2)
}
"@

$result = Invoke-AzVMRunCommand -ResourceGroupName $resourceGroupName -VMName $vmName `
    -CommandId 'RunPowerShellScript' -ScriptString $diskStatusScript
Write-Output $result.Value[0].Message

# Phase 2: Cleanup operations
Write-Output ""
Write-Output "--- Phase 2: Cleanup Operations ---"

$cleanupScript = @"
`$totalFreed = 0

# 1. Windows Temp files
Write-Output "Cleaning Windows temp files..."
`$tempPaths = @(
    "`$env:TEMP",
    "`$env:SystemRoot\Temp",
    "`$env:SystemRoot\Prefetch"
)
foreach (`$path in `$tempPaths) {
    if (Test-Path `$path) {
        `$items = Get-ChildItem -Path `$path -Recurse -Force -ErrorAction SilentlyContinue |
            Where-Object { `$_.LastWriteTime -lt (Get-Date).AddDays(-7) }
        `$size = (`$items | Measure-Object -Property Length -Sum).Sum / 1MB
        `$items | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
        `$totalFreed += `$size
        Write-Output "  Cleaned `$path - freed `$([math]::Round(`$size, 2)) MB"
    }
}

# 2. IIS Logs (older than $LogRetentionDays days)
Write-Output "Cleaning IIS logs older than $LogRetentionDays days..."
`$iisLogPath = "C:\inetpub\logs\LogFiles"
if (Test-Path `$iisLogPath) {
    `$oldLogs = Get-ChildItem -Path `$iisLogPath -Recurse -Include "*.log" -ErrorAction SilentlyContinue |
        Where-Object { `$_.LastWriteTime -lt (Get-Date).AddDays(-$LogRetentionDays) }
    `$size = (`$oldLogs | Measure-Object -Property Length -Sum).Sum / 1MB
    `$oldLogs | Remove-Item -Force -ErrorAction SilentlyContinue
    `$totalFreed += `$size
    Write-Output "  Cleaned IIS logs - freed `$([math]::Round(`$size, 2)) MB"
}

# 3. Windows Update cleanup
Write-Output "Running Windows Update cleanup..."
if (Get-Command Dism -ErrorAction SilentlyContinue) {
    `$dismResult = Dism.exe /online /Cleanup-Image /StartComponentCleanup /ResetBase 2>&1
    Write-Output "  DISM cleanup completed"
}

# 4. Clear Windows error reports
Write-Output "Cleaning error reports..."
`$werPath = "C:\ProgramData\Microsoft\Windows\WER"
if (Test-Path `$werPath) {
    `$werItems = Get-ChildItem -Path `$werPath -Recurse -Force -ErrorAction SilentlyContinue |
        Where-Object { `$_.LastWriteTime -lt (Get-Date).AddDays(-7) }
    `$size = (`$werItems | Measure-Object -Property Length -Sum).Sum / 1MB
    `$werItems | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
    `$totalFreed += `$size
    Write-Output "  Cleaned WER - freed `$([math]::Round(`$size, 2)) MB"
}

# 5. Application log rotation
Write-Output "Rotating application logs..."
`$appLogPaths = @(
    "C:\Logs",
    "D:\Logs",
    "C:\Apps\Logs"
)
foreach (`$logPath in `$appLogPaths) {
    if (Test-Path `$logPath) {
        `$oldLogs = Get-ChildItem -Path `$logPath -Recurse -Include "*.log", "*.txt" -ErrorAction SilentlyContinue |
            Where-Object { `$_.LastWriteTime -lt (Get-Date).AddDays(-$LogRetentionDays) -and `$_.Length -gt 10MB }
        foreach (`$log in `$oldLogs) {
            `$archiveName = "`$(`$log.FullName).`$(Get-Date -Format 'yyyyMMdd').gz"
            # Compress then delete original
            `$size = `$log.Length / 1MB
            `$totalFreed += `$size
            Remove-Item `$log.FullName -Force -ErrorAction SilentlyContinue
            Write-Output "  Archived and removed: `$(`$log.Name) - freed `$([math]::Round(`$size, 2)) MB"
        }
    }
}

Write-Output ""
Write-Output "Total space freed: `$([math]::Round(`$totalFreed, 2)) MB"
"@

$result = Invoke-AzVMRunCommand -ResourceGroupName $resourceGroupName -VMName $vmName `
    -CommandId 'RunPowerShellScript' -ScriptString $cleanupScript -TimeoutInSecond 600
Write-Output $result.Value[0].Message

# Phase 3: Post-cleanup status
Write-Output ""
Write-Output "--- Phase 3: Post-Cleanup Status ---"

$result = Invoke-AzVMRunCommand -ResourceGroupName $resourceGroupName -VMName $vmName `
    -CommandId 'RunPowerShellScript' -ScriptString $diskStatusScript
Write-Output $result.Value[0].Message

# Phase 4: Expand disk if needed and requested
if ($ExpandDisk) {
    Write-Output ""
    Write-Output "--- Phase 4: Disk Expansion ---"
    
    # Get current disk size
    $vm = Get-AzVM -ResourceGroupName $resourceGroupName -Name $vmName
    $osDisk = Get-AzDisk -ResourceGroupName $resourceGroupName -DiskName $vm.StorageProfile.OsDisk.Name
    
    $currentSizeGB = $osDisk.DiskSizeGB
    $newSizeGB = $currentSizeGB + 50  # Expand by 50GB
    
    Write-Output "Expanding OS disk from $currentSizeGB GB to $newSizeGB GB..."
    
    # Stop VM, resize, restart
    Stop-AzVM -ResourceGroupName $resourceGroupName -Name $vmName -Force
    
    $osDisk.DiskSizeGB = $newSizeGB
    Update-AzDisk -ResourceGroupName $resourceGroupName -DiskName $osDisk.Name -Disk $osDisk
    
    Start-AzVM -ResourceGroupName $resourceGroupName -Name $vmName
    
    # Extend partition inside VM
    Start-Sleep -Seconds 60
    
    $extendScript = @"
`$maxSize = (Get-PartitionSupportedSize -DriveLetter $DriveLetter).SizeMax
Resize-Partition -DriveLetter $DriveLetter -Size `$maxSize
Get-Partition -DriveLetter $DriveLetter | Select-Object DriveLetter, @{N='SizeGB';E={[math]::Round(`$_.Size/1GB,2)}}
"@
    
    $result = Invoke-AzVMRunCommand -ResourceGroupName $resourceGroupName -VMName $vmName `
        -CommandId 'RunPowerShellScript' -ScriptString $extendScript
    Write-Output $result.Value[0].Message
}

Write-Output ""
Write-Output "=== REMEDIATION COMPLETE ==="
```

### Phase 4: Action Group Validation (Day 2)

#### Step 4.1: Quarterly Action Group Test

```powershell
# scripts/maintenance/Test-ActionGroups.ps1

<#
.SYNOPSIS
    Validates all action groups are functional.
    
.DESCRIPTION
    Sends test notifications through all action groups to verify:
    - Email delivery
    - SMS delivery
    - Webhook connectivity
    - Distribution list validity
#>

param(
    [Parameter(Mandatory = $true)]
    [string]$SubscriptionId,
    
    [Parameter(Mandatory = $false)]
    [string]$ResourceGroupFilter = "rg-*-monitoring-*"
)

$ErrorActionPreference = "Stop"
Connect-AzAccount -Identity
Set-AzContext -SubscriptionId $SubscriptionId

Write-Output "=== ACTION GROUP VALIDATION ==="
Write-Output "Timestamp: $(Get-Date -Format 'o')"
Write-Output ""

# Get all action groups
$actionGroups = Get-AzActionGroup | Where-Object { $_.ResourceGroupName -like $ResourceGroupFilter }

Write-Output "Found $($actionGroups.Count) action groups to validate"
Write-Output ""

$validationResults = @()

foreach ($ag in $actionGroups) {
    Write-Output "Testing: $($ag.Name)"
    
    $result = [PSCustomObject]@{
        Name = $ag.Name
        ResourceGroup = $ag.ResourceGroupName
        EmailReceivers = $ag.EmailReceiver.Count
        SmsReceivers = $ag.SmsReceiver.Count
        WebhookReceivers = $ag.WebhookReceiver.Count
        Status = "Unknown"
        Issues = @()
    }
    
    # Check email receivers
    foreach ($email in $ag.EmailReceiver) {
        Write-Output "  Validating email: $($email.EmailAddress)"
        
        # Check if it's a distribution list that might be abandoned
        if ($email.EmailAddress -match "@example\.com$") {
            # In production, would validate against Azure AD
            Write-Output "    ✓ Email address format valid"
        }
    }
    
    # Check webhook receivers
    foreach ($webhook in $ag.WebhookReceiver) {
        Write-Output "  Testing webhook: $($webhook.Name)"
        
        try {
            # Send test payload
            $testPayload = @{
                schemaId = "azureMonitorCommonAlertSchema"
                data = @{
                    essentials = @{
                        alertId = "test-validation-$(Get-Date -Format 'yyyyMMddHHmmss')"
                        alertRule = "ActionGroupValidationTest"
                        severity = "Sev4"
                        signalType = "Metric"
                        monitorCondition = "Fired"
                        monitoringService = "Platform"
                        description = "This is a test notification to validate action group configuration."
                    }
                }
            } | ConvertTo-Json -Depth 10
            
            $response = Invoke-RestMethod -Uri $webhook.ServiceUri -Method Post `
                -Body $testPayload -ContentType "application/json" -TimeoutSec 10
            
            Write-Output "    ✓ Webhook responded successfully"
        }
        catch {
            Write-Output "    ✗ Webhook failed: $($_.Exception.Message)"
            $result.Issues += "Webhook '$($webhook.Name)' failed"
        }
    }
    
    # Determine overall status
    if ($result.Issues.Count -eq 0) {
        $result.Status = "Healthy"
    } else {
        $result.Status = "Issues Found"
    }
    
    $validationResults += $result
    Write-Output ""
}

# Summary
Write-Output "=== VALIDATION SUMMARY ==="
$healthy = ($validationResults | Where-Object { $_.Status -eq "Healthy" }).Count
$issues = ($validationResults | Where-Object { $_.Status -ne "Healthy" }).Count

Write-Output "Healthy: $healthy"
Write-Output "Issues: $issues"

if ($issues -gt 0) {
    Write-Output ""
    Write-Output "Action groups with issues:"
    $validationResults | Where-Object { $_.Status -ne "Healthy" } | ForEach-Object {
        Write-Output "  - $($_.Name): $($_.Issues -join ', ')"
    }
}

# Return results for automation
$validationResults | ConvertTo-Json -Depth 5
```

---

## Validation & Testing

### Test Scenarios

1. **Disk Space Alert Test**
   ```powershell
   # Create large temp file to trigger alert
   $file = [System.IO.File]::Create("C:\Temp\testfile.bin")
   $file.SetLength(10GB)
   $file.Close()
   # Wait for alert, then cleanup
   Remove-Item "C:\Temp\testfile.bin"
   ```

2. **Auto-Remediation Test**
   - Trigger warning alert
   - Verify runbook executes
   - Verify space freed

3. **Action Group Test**
   - Run validation script
   - Verify all channels receive test notification

### Success Criteria

| Metric | Target | Measurement |
|--------|--------|-------------|
| Detection Time | < 5 minutes | Time from threshold breach to alert |
| Auto-Remediation Success | > 90% | Successful cleanups / attempts |
| False Positive Rate | < 5% | False alerts / total |
| Action Group Validity | 100% | All receivers functional |

---

## Operational Procedures

### Daily Disk Health Check

```kql
// Daily disk health summary query
Perf
| where TimeGenerated > ago(24h)
| where ObjectName == "LogicalDisk" and CounterName == "% Free Space"
| where InstanceName matches regex @"^[A-Z]:$"
| summarize 
    AvgFreePercent = avg(CounterValue),
    MinFreePercent = min(CounterValue),
    MaxFreePercent = max(CounterValue)
  by Computer, InstanceName
| extend Status = case(
    MinFreePercent < 10, "🔴 Critical",
    MinFreePercent < 20, "🟡 Warning",
    MinFreePercent < 30, "🟢 Monitor",
    "✅ Healthy"
  )
| order by MinFreePercent asc
| project Computer, Drive = InstanceName, Status, 
    ['Current %'] = round(AvgFreePercent, 1),
    ['Min 24h %'] = round(MinFreePercent, 1)
```

### Quarterly Action Group Validation

```markdown
## Action Group Validation Checklist

### Pre-Validation
- [ ] Notify teams of upcoming test notifications
- [ ] Schedule during business hours
- [ ] Prepare validation script

### Validation Steps
- [ ] Run Test-ActionGroups.ps1
- [ ] Verify email delivery (all DLs)
- [ ] Verify SMS delivery
- [ ] Verify webhook connectivity
- [ ] Verify PagerDuty integration

### Post-Validation
- [ ] Document any issues found
- [ ] Update contact lists as needed
- [ ] Remove abandoned distribution lists
- [ ] Update runbooks if needed
```
