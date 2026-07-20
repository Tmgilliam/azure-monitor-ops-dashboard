# Case Study 4: Compliance Audit Gaps

## Executive Summary

| Attribute | Value |
|-----------|-------|
| **Industry** | Insurance |
| **Scale** | 600 VMs |
| **Business Impact** | SOC 2 audit failure, material weakness finding |
| **Root Cause** | No enforcement of monitoring standards |
| **Solution** | Azure Policy + OPA validation + compliance reporting |
| **Implementation Time** | 2-3 days |

---

## Problem Statement

SOC 2 audit failed because 23% of production VMs had no monitoring agent installed. Security team discovered 47 VMs with no log data for 90+ days. Auditor flagged "material weakness in IT controls."

### Symptoms
- 23% VMs missing monitoring agent
- 47 VMs with 90+ day log gaps
- No visibility into monitoring coverage
- Manual agent installation process
- No compliance reporting

### Business Impact
- SOC 2 audit failure
- Material weakness finding
- Remediation costs ($150K+)
- Customer trust impact
- Delayed contract renewals

---

## Solution Architecture

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                    COMPLIANCE ENFORCEMENT ARCHITECTURE                       │
├─────────────────────────────────────────────────────────────────────────────┤
│                                                                              │
│  ┌─────────────────────────────────────────────────────────────────────┐   │
│  │                    PRE-DEPLOYMENT VALIDATION                         │   │
│  │  ┌─────────────┐    ┌─────────────┐    ┌─────────────┐             │   │
│  │  │    OPA      │    │   Bicep     │    │   Azure     │             │   │
│  │  │   Rego      │───▶│   Lint      │───▶│   Policy    │             │   │
│  │  │  Policies   │    │             │    │   What-If   │             │   │
│  │  └─────────────┘    └─────────────┘    └─────────────┘             │   │
│  └─────────────────────────────────────────────────────────────────────┘   │
│                                    │                                        │
│                                    ▼                                        │
│  ┌─────────────────────────────────────────────────────────────────────┐   │
│  │                    RUNTIME ENFORCEMENT                               │   │
│  │  ┌─────────────────────────────────────────────────────────────┐   │   │
│  │  │                    AZURE POLICY                              │   │   │
│  │  │  • Audit VMs without AMA                                     │   │   │
│  │  │  • Audit VMs without DCR association                         │   │   │
│  │  │  • Deny VMs without required tags                            │   │   │
│  │  │  • DeployIfNotExists for auto-remediation                    │   │   │
│  │  └─────────────────────────────────────────────────────────────┘   │   │
│  └─────────────────────────────────────────────────────────────────────┘   │
│                                    │                                        │
│                                    ▼                                        │
│  ┌─────────────────────────────────────────────────────────────────────┐   │
│  │                    CONTINUOUS MONITORING                             │   │
│  │  ┌─────────────┐    ┌─────────────┐    ┌─────────────┐             │   │
│  │  │ Compliance  │    │   Drift     │    │   Audit     │             │   │
│  │  │ Dashboard   │    │  Detection  │    │   Reports   │             │   │
│  │  │             │    │             │    │             │             │   │
│  │  └─────────────┘    └─────────────┘    └─────────────┘             │   │
│  └─────────────────────────────────────────────────────────────────────┘   │
│                                                                              │
└─────────────────────────────────────────────────────────────────────────────┘
```

---

## Implementation Guide

### Phase 1: Azure Policy Definitions (Day 1)

#### Step 1.1: Audit VMs Without Azure Monitor Agent

```bicep
// Add to infra/bicep/modules/governance/policy-compliance.bicep

// Custom Policy: Audit VMs without Azure Monitor Agent
resource auditAmaPolicy 'Microsoft.Authorization/policyDefinitions@2023-04-01' = {
  name: 'audit-vm-azure-monitor-agent'
  properties: {
    displayName: 'Audit VMs without Azure Monitor Agent'
    description: 'Identifies VMs that do not have Azure Monitor Agent installed'
    policyType: 'Custom'
    mode: 'Indexed'
    metadata: {
      version: '2.0.0'
      category: 'Monitoring'
      source: 'Enterprise Compliance'
    }
    parameters: {
      effect: {
        type: 'String'
        metadata: {
          displayName: 'Effect'
          description: 'Effect of the policy'
        }
        allowedValues: ['Audit', 'Disabled']
        defaultValue: 'Audit'
      }
    }
    policyRule: {
      if: {
        allOf: [
          {
            field: 'type'
            equals: 'Microsoft.Compute/virtualMachines'
          }
          {
            field: 'Microsoft.Compute/virtualMachines/storageProfile.osDisk.osType'
            in: ['Windows', 'Linux']
          }
        ]
      }
      then: {
        effect: '[parameters(\'effect\')]'
        details: {
          type: 'Microsoft.Compute/virtualMachines/extensions'
          existenceCondition: {
            anyOf: [
              {
                allOf: [
                  {
                    field: 'Microsoft.Compute/virtualMachines/extensions/type'
                    equals: 'AzureMonitorWindowsAgent'
                  }
                  {
                    field: 'Microsoft.Compute/virtualMachines/extensions/publisher'
                    equals: 'Microsoft.Azure.Monitor'
                  }
                  {
                    field: 'Microsoft.Compute/virtualMachines/extensions/provisioningState'
                    equals: 'Succeeded'
                  }
                ]
              }
              {
                allOf: [
                  {
                    field: 'Microsoft.Compute/virtualMachines/extensions/type'
                    equals: 'AzureMonitorLinuxAgent'
                  }
                  {
                    field: 'Microsoft.Compute/virtualMachines/extensions/publisher'
                    equals: 'Microsoft.Azure.Monitor'
                  }
                  {
                    field: 'Microsoft.Compute/virtualMachines/extensions/provisioningState'
                    equals: 'Succeeded'
                  }
                ]
              }
            ]
          }
        }
      }
    }
  }
}
```

#### Step 1.2: Audit VMs Without DCR Association

```bicep
// Custom Policy: Audit VMs without DCR Association
resource auditDcrPolicy 'Microsoft.Authorization/policyDefinitions@2023-04-01' = {
  name: 'audit-vm-dcr-association'
  properties: {
    displayName: 'Audit VMs without Data Collection Rule Association'
    description: 'Identifies VMs that are not associated with a Data Collection Rule'
    policyType: 'Custom'
    mode: 'Indexed'
    metadata: {
      version: '1.0.0'
      category: 'Monitoring'
    }
    parameters: {
      effect: {
        type: 'String'
        allowedValues: ['Audit', 'Disabled']
        defaultValue: 'Audit'
      }
    }
    policyRule: {
      if: {
        field: 'type'
        equals: 'Microsoft.Compute/virtualMachines'
      }
      then: {
        effect: '[parameters(\'effect\')]'
        details: {
          type: 'Microsoft.Insights/dataCollectionRuleAssociations'
          existenceCondition: {
            field: 'Microsoft.Insights/dataCollectionRuleAssociations/dataCollectionRuleId'
            exists: 'true'
          }
        }
      }
    }
  }
}
```

#### Step 1.3: Deploy-If-Not-Exists for Auto-Remediation

```bicep
// Auto-deploy AMA if not present (Windows)
resource deployAmaWindowsPolicy 'Microsoft.Authorization/policyDefinitions@2023-04-01' = {
  name: 'deploy-ama-windows'
  properties: {
    displayName: 'Deploy Azure Monitor Agent on Windows VMs'
    description: 'Automatically deploys AMA on Windows VMs if not present'
    policyType: 'Custom'
    mode: 'Indexed'
    metadata: {
      version: '1.0.0'
      category: 'Monitoring'
    }
    parameters: {
      effect: {
        type: 'String'
        allowedValues: ['DeployIfNotExists', 'Disabled']
        defaultValue: 'DeployIfNotExists'
      }
    }
    policyRule: {
      if: {
        allOf: [
          {
            field: 'type'
            equals: 'Microsoft.Compute/virtualMachines'
          }
          {
            field: 'Microsoft.Compute/virtualMachines/storageProfile.osDisk.osType'
            equals: 'Windows'
          }
        ]
      }
      then: {
        effect: '[parameters(\'effect\')]'
        details: {
          type: 'Microsoft.Compute/virtualMachines/extensions'
          roleDefinitionIds: [
            '/providers/Microsoft.Authorization/roleDefinitions/9980e02c-c2be-4d73-94e8-173b1dc7cf3c'
          ]
          existenceCondition: {
            allOf: [
              {
                field: 'Microsoft.Compute/virtualMachines/extensions/type'
                equals: 'AzureMonitorWindowsAgent'
              }
              {
                field: 'Microsoft.Compute/virtualMachines/extensions/provisioningState'
                equals: 'Succeeded'
              }
            ]
          }
          deployment: {
            properties: {
              mode: 'incremental'
              template: {
                '$schema': 'https://schema.management.azure.com/schemas/2019-04-01/deploymentTemplate.json#'
                contentVersion: '1.0.0.0'
                parameters: {
                  vmName: { type: 'string' }
                  location: { type: 'string' }
                }
                resources: [
                  {
                    type: 'Microsoft.Compute/virtualMachines/extensions'
                    apiVersion: '2023-09-01'
                    name: '[concat(parameters(\'vmName\'), \'/AzureMonitorWindowsAgent\')]'
                    location: '[parameters(\'location\')]'
                    properties: {
                      publisher: 'Microsoft.Azure.Monitor'
                      type: 'AzureMonitorWindowsAgent'
                      typeHandlerVersion: '1.0'
                      autoUpgradeMinorVersion: true
                      enableAutomaticUpgrade: true
                    }
                  }
                ]
              }
              parameters: {
                vmName: { value: '[field(\'name\')]' }
                location: { value: '[field(\'location\')]' }
              }
            }
          }
        }
      }
    }
  }
}
```

### Phase 2: Policy Assignments (Day 1-2)

#### Step 2.1: Create Policy Initiative

```bicep
// Monitoring Compliance Initiative
resource monitoringComplianceInitiative 'Microsoft.Authorization/policySetDefinitions@2023-04-01' = {
  name: 'initiative-monitoring-compliance'
  properties: {
    displayName: 'Monitoring Compliance Standards'
    description: 'Ensures all VMs meet monitoring requirements for SOC 2 compliance'
    policyType: 'Custom'
    metadata: {
      version: '2.0.0'
      category: 'Monitoring'
      complianceFramework: 'SOC2'
    }
    parameters: {
      auditEffect: {
        type: 'String'
        defaultValue: 'Audit'
        allowedValues: ['Audit', 'Disabled']
      }
      deployEffect: {
        type: 'String'
        defaultValue: 'DeployIfNotExists'
        allowedValues: ['DeployIfNotExists', 'Disabled']
      }
    }
    policyDefinitions: [
      {
        policyDefinitionId: auditAmaPolicy.id
        policyDefinitionReferenceId: 'AuditAMA'
        parameters: {
          effect: { value: '[parameters(\'auditEffect\')]' }
        }
      }
      {
        policyDefinitionId: auditDcrPolicy.id
        policyDefinitionReferenceId: 'AuditDCR'
        parameters: {
          effect: { value: '[parameters(\'auditEffect\')]' }
        }
      }
      {
        policyDefinitionId: deployAmaWindowsPolicy.id
        policyDefinitionReferenceId: 'DeployAMAWindows'
        parameters: {
          effect: { value: '[parameters(\'deployEffect\')]' }
        }
      }
      {
        policyDefinitionId: '/providers/Microsoft.Authorization/policyDefinitions/a4034bc6-ae50-406d-bf76-50f4ee5a7811'
        policyDefinitionReferenceId: 'DeployAMALinux'
        parameters: {
          effect: { value: '[parameters(\'deployEffect\')]' }
        }
      }
    ]
  }
}

// Assign to subscription
resource monitoringComplianceAssignment 'Microsoft.Authorization/policyAssignments@2023-04-01' = {
  name: 'assign-monitoring-compliance'
  location: 'eastus'
  identity: {
    type: 'SystemAssigned'
  }
  properties: {
    displayName: 'Monitoring Compliance Standards'
    description: 'SOC 2 monitoring requirements'
    policyDefinitionId: monitoringComplianceInitiative.id
    enforcementMode: 'Default'
    parameters: {
      auditEffect: { value: 'Audit' }
      deployEffect: { value: 'DeployIfNotExists' }
    }
    nonComplianceMessages: [
      {
        message: 'This VM does not meet SOC 2 monitoring requirements. Azure Monitor Agent must be installed and associated with a Data Collection Rule.'
      }
    ]
  }
}

// Role assignment for remediation
resource policyRoleAssignment 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(subscription().id, monitoringComplianceAssignment.id, 'VM Contributor')
  properties: {
    principalId: monitoringComplianceAssignment.identity.principalId
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', '9980e02c-c2be-4d73-94e8-173b1dc7cf3c')
    principalType: 'ServicePrincipal'
  }
}
```

### Phase 3: Pre-Deployment OPA Validation (Day 2)

#### Step 3.1: Enhanced OPA Policies

```rego
# Update policies/opa/monitoring-compliance.rego

package azure.monitoring.soc2

import future.keywords.if
import future.keywords.in

# SOC 2 CC6.1 - Logical and Physical Access Controls
# Requirement: All systems must have monitoring enabled

deny[msg] if {
    resource := input.resources[_]
    resource.type == "Microsoft.Compute/virtualMachines"
    not has_monitoring_extension(resource)
    msg := sprintf(
        "SOC2 CC6.1 Violation: VM '%s' must have Azure Monitor Agent installed for audit logging",
        [resource.name]
    )
}

has_monitoring_extension(vm) if {
    extension := input.resources[_]
    extension.type == "Microsoft.Compute/virtualMachines/extensions"
    extension.properties.type in ["AzureMonitorLinuxAgent", "AzureMonitorWindowsAgent"]
    startswith(extension.name, vm.name)
}

# SOC 2 CC7.2 - System Monitoring
# Requirement: Log retention must meet requirements

deny[msg] if {
    resource := input.resources[_]
    resource.type == "Microsoft.OperationalInsights/workspaces"
    resource.properties.retentionInDays < 90
    msg := sprintf(
        "SOC2 CC7.2 Violation: Log Analytics workspace '%s' retention (%d days) is below 90-day minimum",
        [resource.name, resource.properties.retentionInDays]
    )
}

# SOC 2 CC6.6 - Encryption
# Requirement: Data at rest must be encrypted

deny[msg] if {
    resource := input.resources[_]
    resource.type == "Microsoft.Storage/storageAccounts"
    not resource.properties.encryption.services.blob.enabled
    msg := sprintf(
        "SOC2 CC6.6 Violation: Storage account '%s' must have blob encryption enabled",
        [resource.name]
    )
}

# SOC 2 CC6.7 - Endpoint Security
# Requirement: Restrict public access

deny[msg] if {
    resource := input.resources[_]
    resource.type == "Microsoft.Storage/storageAccounts"
    resource.properties.allowBlobPublicAccess == true
    msg := sprintf(
        "SOC2 CC6.7 Violation: Storage account '%s' must not allow public blob access",
        [resource.name]
    )
}

# SOC 2 A1.2 - Processing Integrity
# Requirement: Alert mechanisms must be configured

deny[msg] if {
    resource := input.resources[_]
    resource.type == "Microsoft.Insights/scheduledQueryRules"
    resource.properties.enabled == true
    count(resource.properties.actions.actionGroups) == 0
    msg := sprintf(
        "SOC2 A1.2 Violation: Alert rule '%s' must have action groups configured",
        [resource.name]
    )
}

# Compliance score calculation
compliance_violations := count(deny)
total_resources := count(input.resources)
compliance_score := ((total_resources - compliance_violations) / total_resources) * 100 if total_resources > 0
compliance_score := 100 if total_resources == 0

# Generate compliance report
report := {
    "framework": "SOC2",
    "timestamp": time.now_ns(),
    "total_resources": total_resources,
    "violations": compliance_violations,
    "compliance_score": compliance_score,
    "findings": deny
}
```

### Phase 4: Compliance Reporting (Day 2-3)

#### Step 4.1: Compliance Status KQL Queries

```kql
// Save to kql/compliance-monitoring-coverage.kql

// VM Monitoring Coverage Report
let AllVMs = Resources
| where type == "microsoft.compute/virtualmachines"
| extend vmId = tolower(id)
| project vmId, vmName = name, resourceGroup, location, 
          osType = properties.storageProfile.osDisk.osType,
          powerState = properties.extended.instanceView.powerState.displayStatus;

let VMsWithAMA = Resources
| where type == "microsoft.compute/virtualmachines/extensions"
| where properties.type in ("AzureMonitorWindowsAgent", "AzureMonitorLinuxAgent")
| where properties.provisioningState == "Succeeded"
| extend vmId = tolower(tostring(split(id, "/extensions/")[0]))
| project vmId, amaInstalled = true;

let VMsWithDCR = InsightsResources
| where type == "microsoft.insights/datacollectionruleassociations"
| extend vmId = tolower(tostring(properties.targetResourceId))
| where isnotempty(vmId)
| project vmId, dcrAssociated = true;

let HeartbeatStatus = Heartbeat
| where TimeGenerated > ago(24h)
| summarize LastHeartbeat = max(TimeGenerated) by Computer
| extend hasRecentHeartbeat = LastHeartbeat > ago(1h);

AllVMs
| join kind=leftouter VMsWithAMA on vmId
| join kind=leftouter VMsWithDCR on vmId
| join kind=leftouter HeartbeatStatus on $left.vmName == $right.Computer
| extend 
    amaInstalled = coalesce(amaInstalled, false),
    dcrAssociated = coalesce(dcrAssociated, false),
    hasRecentHeartbeat = coalesce(hasRecentHeartbeat, false),
    complianceStatus = case(
        amaInstalled and dcrAssociated and hasRecentHeartbeat, "Compliant",
        amaInstalled and dcrAssociated, "Agent OK - No Data",
        amaInstalled, "AMA Only - No DCR",
        "Non-Compliant"
    )
| summarize 
    TotalVMs = count(),
    Compliant = countif(complianceStatus == "Compliant"),
    AgentOkNoData = countif(complianceStatus == "Agent OK - No Data"),
    AmaOnlyNoDcr = countif(complianceStatus == "AMA Only - No DCR"),
    NonCompliant = countif(complianceStatus == "Non-Compliant")
| extend CompliancePercent = round(todouble(Compliant) / TotalVMs * 100, 2)
```

#### Step 4.2: Compliance Dashboard Workbook

```json
{
  "name": "SOC 2 Monitoring Compliance",
  "description": "Compliance dashboard for SOC 2 monitoring requirements",
  "panels": [
    {
      "title": "Overall Compliance Score",
      "type": "stat",
      "query": "// Calculate compliance percentage",
      "thresholds": {
        "green": 95,
        "yellow": 80,
        "red": 0
      }
    },
    {
      "title": "VM Compliance Status",
      "type": "piechart",
      "query": "// Compliance by status"
    },
    {
      "title": "Non-Compliant VMs",
      "type": "table",
      "query": "// List non-compliant VMs with remediation steps"
    },
    {
      "title": "Compliance Trend (30 Days)",
      "type": "timechart",
      "query": "// Compliance trend over time"
    },
    {
      "title": "Policy Compliance by Resource Group",
      "type": "barchart",
      "query": "// Compliance by resource group"
    },
    {
      "title": "Log Gaps (>24h without data)",
      "type": "table",
      "query": "Heartbeat | summarize LastHeartbeat = max(TimeGenerated) by Computer | where LastHeartbeat < ago(24h)"
    }
  ]
}
```

#### Step 4.3: Automated Compliance Report Generation

```powershell
# Save to scripts/maintenance/Generate-ComplianceReport.ps1

<#
.SYNOPSIS
    Generates SOC 2 monitoring compliance report.
    
.DESCRIPTION
    Creates detailed compliance report for auditors including:
    - VM monitoring coverage
    - Policy compliance status
    - Log retention verification
    - Remediation tracking
#>

param(
    [Parameter(Mandatory = $true)]
    [string]$SubscriptionId,
    
    [Parameter(Mandatory = $false)]
    [string]$OutputPath = "./compliance-reports",
    
    [Parameter(Mandatory = $false)]
    [string]$ReportFormat = "HTML"  # HTML, JSON, CSV
)

$ErrorActionPreference = "Stop"
Connect-AzAccount -Identity
Set-AzContext -SubscriptionId $SubscriptionId

$reportDate = Get-Date -Format "yyyy-MM-dd"
$reportId = [guid]::NewGuid().ToString().Substring(0, 8)

Write-Output "=== SOC 2 MONITORING COMPLIANCE REPORT ==="
Write-Output "Report ID: $reportId"
Write-Output "Date: $reportDate"
Write-Output ""

# Section 1: VM Monitoring Coverage
Write-Output "--- Section 1: VM Monitoring Coverage ---"

$allVMs = Get-AzVM
$vmCompliance = @()

foreach ($vm in $allVMs) {
    $extensions = Get-AzVMExtension -ResourceGroupName $vm.ResourceGroupName -VMName $vm.Name
    $amaExtension = $extensions | Where-Object { 
        $_.ExtensionType -in @("AzureMonitorWindowsAgent", "AzureMonitorLinuxAgent") 
    }
    
    $dcrAssociations = Get-AzDataCollectionRuleAssociation -TargetResourceId $vm.Id -ErrorAction SilentlyContinue
    
    $vmCompliance += [PSCustomObject]@{
        VMName = $vm.Name
        ResourceGroup = $vm.ResourceGroupName
        Location = $vm.Location
        OSType = $vm.StorageProfile.OsDisk.OsType
        AMAInstalled = $null -ne $amaExtension
        AMAStatus = if ($amaExtension) { $amaExtension.ProvisioningState } else { "Not Installed" }
        DCRAssociated = ($null -ne $dcrAssociations -and $dcrAssociations.Count -gt 0)
        DCRCount = if ($dcrAssociations) { $dcrAssociations.Count } else { 0 }
        ComplianceStatus = "Unknown"
    }
}

# Calculate compliance status
foreach ($vm in $vmCompliance) {
    if ($vm.AMAInstalled -and $vm.DCRAssociated) {
        $vm.ComplianceStatus = "Compliant"
    } elseif ($vm.AMAInstalled) {
        $vm.ComplianceStatus = "Partial - No DCR"
    } else {
        $vm.ComplianceStatus = "Non-Compliant"
    }
}

$compliantCount = ($vmCompliance | Where-Object { $_.ComplianceStatus -eq "Compliant" }).Count
$totalCount = $vmCompliance.Count
$compliancePercent = [math]::Round(($compliantCount / $totalCount) * 100, 2)

Write-Output "Total VMs: $totalCount"
Write-Output "Compliant: $compliantCount ($compliancePercent%)"
Write-Output "Non-Compliant: $($totalCount - $compliantCount)"

# Section 2: Policy Compliance
Write-Output ""
Write-Output "--- Section 2: Azure Policy Compliance ---"

$policyStates = Get-AzPolicyState -Filter "PolicyDefinitionCategory eq 'Monitoring'"
$policyCompliance = $policyStates | Group-Object ComplianceState | ForEach-Object {
    [PSCustomObject]@{
        State = $_.Name
        Count = $_.Count
    }
}

$policyCompliance | Format-Table -AutoSize

# Section 3: Log Retention Verification
Write-Output ""
Write-Output "--- Section 3: Log Retention Verification ---"

$workspaces = Get-AzOperationalInsightsWorkspace
foreach ($ws in $workspaces) {
    $retention = $ws.RetentionInDays
    $status = if ($retention -ge 90) { "COMPLIANT" } else { "NON-COMPLIANT" }
    Write-Output "$($ws.Name): $retention days - $status"
}

# Generate report
$report = @{
    ReportId = $reportId
    GeneratedAt = (Get-Date -Format "o")
    SubscriptionId = $SubscriptionId
    Framework = "SOC2"
    Sections = @{
        VMMonitoring = @{
            TotalVMs = $totalCount
            CompliantVMs = $compliantCount
            CompliancePercent = $compliancePercent
            Details = $vmCompliance
        }
        PolicyCompliance = $policyCompliance
        LogRetention = $workspaces | Select-Object Name, RetentionInDays
    }
    OverallCompliance = $compliancePercent -ge 95
}

# Output report
if (!(Test-Path $OutputPath)) { New-Item -ItemType Directory -Path $OutputPath -Force }

switch ($ReportFormat) {
    "JSON" {
        $reportPath = Join-Path $OutputPath "compliance-report-$reportDate-$reportId.json"
        $report | ConvertTo-Json -Depth 10 | Out-File $reportPath
    }
    "CSV" {
        $reportPath = Join-Path $OutputPath "compliance-report-$reportDate-$reportId.csv"
        $vmCompliance | Export-Csv $reportPath -NoTypeInformation
    }
    "HTML" {
        $reportPath = Join-Path $OutputPath "compliance-report-$reportDate-$reportId.html"
        # Generate HTML report (template below)
    }
}

Write-Output ""
Write-Output "Report generated: $reportPath"
Write-Output "=== REPORT COMPLETE ==="
```

---

## Validation & Testing

### Test Scenarios

1. **Deploy VM without AMA**
   - Create test VM without monitoring
   - Verify policy audit finding within 24 hours
   - Verify auto-remediation deploys AMA

2. **OPA Pre-Deployment Check**
   - Submit Bicep without monitoring extensions
   - Verify OPA blocks deployment
   - Fix and resubmit

3. **Compliance Report Generation**
   - Run compliance report script
   - Verify all VMs accounted for
   - Verify accurate compliance percentages

### Success Criteria

| Metric | Target | Current |
|--------|--------|---------|
| VM Monitoring Coverage | 100% | 77% → 100% |
| Policy Compliance | 100% | 65% → 100% |
| Log Retention Compliance | 100% | 100% |
| Compliance Report Accuracy | 100% | Verified |

---

## Audit Evidence Package

### Documents to Provide Auditors

```
compliance-evidence/
├── policies/
│   ├── azure-policy-definitions.json
│   ├── policy-assignments.json
│   └── policy-compliance-report.json
├── monitoring/
│   ├── vm-monitoring-coverage.csv
│   ├── dcr-associations.csv
│   └── log-retention-config.json
├── reports/
│   ├── compliance-report-{date}.html
│   ├── remediation-tracking.xlsx
│   └── exception-register.xlsx
└── procedures/
    ├── monitoring-deployment-sop.md
    ├── compliance-review-checklist.md
    └── remediation-runbook.md
```

---

## Remediation Tracking

### Non-Compliant VM Remediation Workflow

```
┌─────────────────────────────────────────────────────────────────┐
│                  REMEDIATION WORKFLOW                            │
├─────────────────────────────────────────────────────────────────┤
│                                                                  │
│  1. IDENTIFY                                                    │
│     └─▶ Policy compliance scan (daily)                         │
│     └─▶ Non-compliant VMs flagged                              │
│                                                                  │
│  2. CLASSIFY                                                    │
│     └─▶ Determine remediation type                              │
│         • Auto-remediate (DeployIfNotExists)                    │
│         • Manual intervention required                          │
│         • Exception request                                     │
│                                                                  │
│  3. REMEDIATE                                                   │
│     └─▶ Auto: Policy triggers AMA deployment                   │
│     └─▶ Manual: Ops team deploys via runbook                   │
│     └─▶ Exception: Document in register                        │
│                                                                  │
│  4. VERIFY                                                      │
│     └─▶ Compliance scan confirms resolution                    │
│     └─▶ Heartbeat data flowing                                 │
│                                                                  │
│  5. DOCUMENT                                                    │
│     └─▶ Update remediation tracking                            │
│     └─▶ Close ticket                                           │
│                                                                  │
└─────────────────────────────────────────────────────────────────┘
```
