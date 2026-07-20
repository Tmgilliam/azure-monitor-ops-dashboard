# Case Study 5: Runaway Cloud Costs

## Executive Summary

| Attribute | Value |
|-----------|-------|
| **Industry** | Media & Entertainment |
| **Scale** | 800 VMs |
| **Business Impact** | 340% budget overrun ($45K → $198K) |
| **Root Cause** | No budget alerts, no tag enforcement |
| **Solution** | FinOps automation + budget alerts + tagging policies |
| **Implementation Time** | 1-2 days |

---

## Problem Statement

Development team left 200 high-memory VMs running over a holiday weekend. Monthly Azure bill jumped from $45K to $198K. Finance discovered the overrun 3 weeks later during invoice review.

### Symptoms
- Unexpected 340% cost increase
- No visibility into resource costs by team
- Resources without cost allocation tags
- No automated cost alerts
- Orphaned/idle resources accumulating

### Business Impact
- $153K unexpected cost
- Budget reallocation required
- Project delays due to cost constraints
- Finance team trust erosion

---

## Solution Architecture

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                        FINOPS AUTOMATION ARCHITECTURE                        │
├─────────────────────────────────────────────────────────────────────────────┤
│                                                                              │
│  ┌─────────────────────────────────────────────────────────────────────┐   │
│  │                    COST VISIBILITY LAYER                             │   │
│  │  ┌─────────────┐    ┌─────────────┐    ┌─────────────┐             │   │
│  │  │   Azure     │    │    Cost     │    │   Tag       │             │   │
│  │  │   Cost      │───▶│   Analysis  │───▶│   Analysis  │             │   │
│  │  │   Export    │    │   Queries   │    │             │             │   │
│  │  └─────────────┘    └─────────────┘    └─────────────┘             │   │
│  └─────────────────────────────────────────────────────────────────────┘   │
│                                    │                                        │
│                                    ▼                                        │
│  ┌─────────────────────────────────────────────────────────────────────┐   │
│  │                    BUDGET MANAGEMENT                                 │   │
│  │  ┌──────────────────────────────────────────────────────────────┐  │   │
│  │  │  Subscription Budget │ Resource Group Budgets │ Tag Budgets  │  │   │
│  │  │  ($45K/month)        │ (by team/project)      │ (by costCenter)│  │   │
│  │  └──────────────────────────────────────────────────────────────┘  │   │
│  └─────────────────────────────────────────────────────────────────────┘   │
│                                    │                                        │
│                                    ▼                                        │
│  ┌─────────────────────────────────────────────────────────────────────┐   │
│  │                    ALERT THRESHOLDS                                  │   │
│  │  ┌────────┐  ┌────────┐  ┌────────┐  ┌────────┐  ┌────────┐       │   │
│  │  │  50%   │  │  75%   │  │  90%   │  │  100%  │  │  110%  │       │   │
│  │  │ Email  │  │ Email  │  │ Teams  │  │ SMS    │  │ Voice  │       │   │
│  │  │        │  │ +Teams │  │ +SMS   │  │ +Voice │  │ +Exec  │       │   │
│  │  └────────┘  └────────┘  └────────┘  └────────┘  └────────┘       │   │
│  └─────────────────────────────────────────────────────────────────────┘   │
│                                    │                                        │
│                                    ▼                                        │
│  ┌─────────────────────────────────────────────────────────────────────┐   │
│  │                    OPTIMIZATION AUTOMATION                           │   │
│  │  • Idle resource detection       • Right-sizing recommendations     │   │
│  │  • Dev/test shutdown scheduling  • Reserved instance suggestions    │   │
│  │  • Orphan resource cleanup       • Storage tier optimization        │   │
│  └─────────────────────────────────────────────────────────────────────┘   │
│                                                                              │
└─────────────────────────────────────────────────────────────────────────────┘
```

---

## Implementation Guide

### Phase 1: Budget Configuration (Day 1)

#### Step 1.1: Subscription-Level Budget with Multi-Threshold Alerts

```bicep
// infra/bicep/finops/subscription-budget.bicep

targetScope = 'subscription'

@description('Monthly budget amount in USD')
param monthlyBudgetAmount int = 50000

@description('Budget start date (first of month)')
param startDate string = '${utcNow('yyyy-MM')}-01'

@description('Finance team email')
param financeEmail string = 'finops@example.com'

@description('Ops team email')
param opsEmail string = 'ops-alerts@example.com'

@description('Management email')
param managementEmail string = 'it-management@example.com'

resource subscriptionBudget 'Microsoft.Consumption/budgets@2023-11-01' = {
  name: 'budget-subscription-monthly'
  properties: {
    category: 'Cost'
    amount: monthlyBudgetAmount
    timeGrain: 'Monthly'
    timePeriod: {
      startDate: startDate
    }
    notifications: {
      // 50% - Informational
      actual_50_Percent: {
        enabled: true
        operator: 'GreaterThan'
        threshold: 50
        thresholdType: 'Actual'
        contactEmails: [financeEmail]
        contactRoles: []
      }
      // 75% - Warning
      actual_75_Percent: {
        enabled: true
        operator: 'GreaterThan'
        threshold: 75
        thresholdType: 'Actual'
        contactEmails: [financeEmail, opsEmail]
        contactRoles: ['Contributor']
      }
      // 90% - Action Required
      actual_90_Percent: {
        enabled: true
        operator: 'GreaterThan'
        threshold: 90
        thresholdType: 'Actual'
        contactEmails: [financeEmail, opsEmail, managementEmail]
        contactRoles: ['Owner', 'Contributor']
      }
      // 100% - Critical
      actual_100_Percent: {
        enabled: true
        operator: 'GreaterThan'
        threshold: 100
        thresholdType: 'Actual'
        contactEmails: [financeEmail, opsEmail, managementEmail]
        contactRoles: ['Owner']
      }
      // 110% Forecasted - Predictive
      forecasted_110_Percent: {
        enabled: true
        operator: 'GreaterThan'
        threshold: 110
        thresholdType: 'Forecasted'
        contactEmails: [financeEmail, opsEmail, managementEmail]
        contactRoles: ['Owner']
      }
    }
  }
}

output budgetId string = subscriptionBudget.id
```

#### Step 1.2: Team/Project-Level Budgets

```bicep
// Resource group level budgets by team

var teamBudgets = [
  { name: 'development', amount: 15000, costCenter: 'DEV-001' }
  { name: 'qa', amount: 5000, costCenter: 'QA-001' }
  { name: 'production', amount: 25000, costCenter: 'PROD-001' }
  { name: 'data-science', amount: 10000, costCenter: 'DS-001' }
]

resource teamBudget 'Microsoft.Consumption/budgets@2023-11-01' = [for team in teamBudgets: {
  name: 'budget-${team.name}-monthly'
  properties: {
    category: 'Cost'
    amount: team.amount
    timeGrain: 'Monthly'
    timePeriod: {
      startDate: startDate
    }
    filter: {
      tags: {
        name: 'costCenter'
        operator: 'In'
        values: [team.costCenter]
      }
    }
    notifications: {
      actual_80_Percent: {
        enabled: true
        operator: 'GreaterThan'
        threshold: 80
        thresholdType: 'Actual'
        contactEmails: ['${team.name}-leads@example.com', financeEmail]
      }
      actual_100_Percent: {
        enabled: true
        operator: 'GreaterThan'
        threshold: 100
        thresholdType: 'Actual'
        contactEmails: ['${team.name}-leads@example.com', financeEmail, managementEmail]
        contactRoles: ['Owner']
      }
    }
  }
}]
```

### Phase 2: Tag Enforcement Policies (Day 1)

#### Step 2.1: Required Tags Policy

```bicep
// Enforce required cost allocation tags

var requiredTags = [
  { name: 'costCenter', description: 'Cost center code for chargeback' }
  { name: 'project', description: 'Project name for cost allocation' }
  { name: 'owner', description: 'Resource owner email' }
  { name: 'environment', description: 'Environment (dev/staging/prod)' }
]

resource requireTagPolicy 'Microsoft.Authorization/policyDefinitions@2023-04-01' = [for tag in requiredTags: {
  name: 'require-tag-${tag.name}'
  properties: {
    displayName: 'Require ${tag.name} tag on resources'
    description: tag.description
    policyType: 'Custom'
    mode: 'Indexed'
    metadata: {
      category: 'Tags'
      version: '1.0.0'
    }
    parameters: {
      effect: {
        type: 'String'
        allowedValues: ['Audit', 'Deny', 'Disabled']
        defaultValue: 'Audit'
      }
    }
    policyRule: {
      if: {
        field: 'tags[\'${tag.name}\']'
        exists: 'false'
      }
      then: {
        effect: '[parameters(\'effect\')]'
      }
    }
  }
}]

// Policy initiative for all required tags
resource tagInitiative 'Microsoft.Authorization/policySetDefinitions@2023-04-01' = {
  name: 'initiative-required-cost-tags'
  properties: {
    displayName: 'Required Cost Allocation Tags'
    description: 'Ensures all resources have required tags for cost allocation'
    policyType: 'Custom'
    metadata: {
      category: 'Tags'
      version: '1.0.0'
    }
    parameters: {
      effect: {
        type: 'String'
        defaultValue: 'Audit'
        allowedValues: ['Audit', 'Deny', 'Disabled']
      }
    }
    policyDefinitions: [for (tag, i) in requiredTags: {
      policyDefinitionId: requireTagPolicy[i].id
      policyDefinitionReferenceId: 'Require-${tag.name}'
      parameters: {
        effect: { value: '[parameters(\'effect\')]' }
      }
    }]
  }
}

// Assign with Deny in production
resource tagPolicyAssignment 'Microsoft.Authorization/policyAssignments@2023-04-01' = {
  name: 'assign-required-cost-tags'
  properties: {
    displayName: 'Required Cost Allocation Tags'
    policyDefinitionId: tagInitiative.id
    enforcementMode: 'Default'
    parameters: {
      effect: { value: 'Deny' }  // Deny in production
    }
    nonComplianceMessages: [
      {
        message: 'Resource must have required cost allocation tags: costCenter, project, owner, environment. Contact finops@example.com for tag values.'
      }
    ]
  }
}
```

### Phase 3: Cost Anomaly Detection (Day 1-2)

#### Step 3.1: Daily Cost Monitoring Alert

```bicep
// Alert for daily cost spikes

resource costSpikeAlert 'Microsoft.Insights/scheduledQueryRules@2023-03-15-preview' = {
  name: 'alert-cost-daily-spike'
  location: location
  properties: {
    displayName: 'Daily Cost Spike Detection'
    description: 'Alerts when daily cost exceeds 150% of 7-day average'
    severity: 2
    enabled: true
    evaluationFrequency: 'P1D'
    scopes: [logAnalyticsWorkspace.id]
    windowSize: 'P1D'
    criteria: {
      allOf: [
        {
          query: '''
            // Compare today's cost to 7-day average
            AzureDiagnostics
            | where Category == "Usage"
            | extend Cost = todouble(properties_s)
            | summarize 
                TodayCost = sumif(Cost, TimeGenerated > ago(1d)),
                AvgWeeklyCost = sumif(Cost, TimeGenerated > ago(8d) and TimeGenerated < ago(1d)) / 7
            | extend 
                CostRatio = TodayCost / AvgWeeklyCost,
                IsSpike = TodayCost > (AvgWeeklyCost * 1.5)
            | where IsSpike == true
          '''
          timeAggregation: 'Count'
          operator: 'GreaterThan'
          threshold: 0
        }
      ]
    }
    actions: {
      actionGroups: [finopsActionGroup.id]
    }
  }
}
```

### Phase 4: Idle Resource Detection (Day 2)

#### Step 4.1: Idle VM Detection Function

```python
# src/functions/cost-optimizer/idle_resource_detector.py

import azure.functions as func
from azure.identity import DefaultAzureCredential
from azure.mgmt.compute import ComputeManagementClient
from azure.mgmt.monitor import MonitorManagementClient
from datetime import datetime, timedelta
import json

app = func.FunctionApp()

IDLE_CPU_THRESHOLD = 5  # Average CPU < 5%
IDLE_DAYS = 7  # Idle for 7+ days


@app.function_name(name="DetectIdleResources")
@app.timer_trigger(schedule="0 0 6 * * *", arg_name="timer")  # Daily at 6 AM
async def detect_idle_resources(timer: func.TimerRequest) -> None:
    """
    Detect idle VMs that are candidates for shutdown or deletion.
    """
    credential = DefaultAzureCredential()
    subscription_id = os.environ["AZURE_SUBSCRIPTION_ID"]
    
    compute_client = ComputeManagementClient(credential, subscription_id)
    monitor_client = MonitorManagementClient(credential, subscription_id)
    
    idle_vms = []
    
    # Get all running VMs
    for vm in compute_client.virtual_machines.list_all():
        # Get instance view to check power state
        instance_view = compute_client.virtual_machines.instance_view(
            vm.id.split('/')[4],  # resource group
            vm.name
        )
        
        power_state = next(
            (s.code for s in instance_view.statuses if s.code.startswith("PowerState/")),
            None
        )
        
        if power_state != "PowerState/running":
            continue
        
        # Check CPU metrics for last 7 days
        end_time = datetime.utcnow()
        start_time = end_time - timedelta(days=IDLE_DAYS)
        
        metrics = monitor_client.metrics.list(
            resource_uri=vm.id,
            timespan=f"{start_time.isoformat()}/{end_time.isoformat()}",
            interval="PT1H",
            metricnames="Percentage CPU",
            aggregation="Average"
        )
        
        cpu_values = []
        for metric in metrics.value:
            for ts in metric.timeseries:
                for data in ts.data:
                    if data.average is not None:
                        cpu_values.append(data.average)
        
        if cpu_values:
            avg_cpu = sum(cpu_values) / len(cpu_values)
            max_cpu = max(cpu_values)
            
            if avg_cpu < IDLE_CPU_THRESHOLD and max_cpu < IDLE_CPU_THRESHOLD * 2:
                # Get cost estimate
                vm_size = vm.hardware_profile.vm_size
                estimated_monthly_cost = estimate_vm_cost(vm_size, vm.location)
                
                idle_vms.append({
                    "name": vm.name,
                    "resourceGroup": vm.id.split('/')[4],
                    "vmSize": vm_size,
                    "location": vm.location,
                    "avgCpu7d": round(avg_cpu, 2),
                    "maxCpu7d": round(max_cpu, 2),
                    "estimatedMonthlyCost": estimated_monthly_cost,
                    "tags": vm.tags or {},
                    "recommendation": "Consider shutdown or deletion"
                })
    
    # Generate report
    report = {
        "reportDate": datetime.utcnow().isoformat(),
        "totalIdleVMs": len(idle_vms),
        "totalPotentialSavings": sum(vm["estimatedMonthlyCost"] for vm in idle_vms),
        "idleVMs": sorted(idle_vms, key=lambda x: x["estimatedMonthlyCost"], reverse=True)
    }
    
    # Send notification if idle resources found
    if idle_vms:
        await send_idle_resource_notification(report)
    
    logging.info(f"Idle resource detection complete: {len(idle_vms)} idle VMs found")


def estimate_vm_cost(vm_size: str, location: str) -> float:
    """Estimate monthly cost for VM size (simplified)."""
    # Simplified cost estimation - use Azure Pricing API in production
    size_costs = {
        "Standard_D2s_v3": 70,
        "Standard_D4s_v3": 140,
        "Standard_D8s_v3": 280,
        "Standard_D16s_v3": 560,
        "Standard_E2s_v3": 90,
        "Standard_E4s_v3": 180,
        "Standard_E8s_v3": 360,
    }
    return size_costs.get(vm_size, 100)


async def send_idle_resource_notification(report: dict):
    """Send notification about idle resources."""
    # Send to Teams/Email via webhook
    webhook_url = os.environ.get("FINOPS_WEBHOOK_URL")
    if webhook_url:
        message = {
            "title": "Idle Resource Report",
            "text": f"Found {report['totalIdleVMs']} idle VMs with potential savings of ${report['totalPotentialSavings']}/month",
            "sections": [
                {
                    "title": "Top 5 Idle VMs by Cost",
                    "facts": [
                        {"name": vm["name"], "value": f"${vm['estimatedMonthlyCost']}/mo - {vm['avgCpu7d']}% avg CPU"}
                        for vm in report["idleVMs"][:5]
                    ]
                }
            ]
        }
        async with aiohttp.ClientSession() as session:
            await session.post(webhook_url, json=message)
```

#### Step 4.2: Dev/Test Auto-Shutdown Schedule

```bicep
// Auto-shutdown for dev/test VMs

resource devShutdownSchedule 'Microsoft.DevTestLab/schedules@2018-09-15' = {
  name: 'shutdown-computevm-${vmName}'
  location: location
  properties: {
    status: 'Enabled'
    taskType: 'ComputeVmShutdownTask'
    dailyRecurrence: {
      time: '1900'  // 7 PM local time
    }
    timeZoneId: 'Eastern Standard Time'
    targetResourceId: vm.id
    notificationSettings: {
      status: 'Enabled'
      timeInMinutes: 30
      emailRecipient: 'dev-team@example.com'
      notificationLocale: 'en'
    }
  }
}
```

### Phase 5: Cost Reporting Dashboard (Day 2)

#### Step 5.1: FinOps Dashboard Workbook

```json
{
  "name": "FinOps Cost Dashboard",
  "panels": [
    {
      "title": "Month-to-Date Spend vs Budget",
      "type": "gauge",
      "query": "// MTD spend compared to monthly budget"
    },
    {
      "title": "Daily Spend Trend",
      "type": "timechart",
      "query": "// 30-day daily spend trend"
    },
    {
      "title": "Cost by Resource Group",
      "type": "piechart",
      "query": "// Cost breakdown by resource group"
    },
    {
      "title": "Cost by Tag (costCenter)",
      "type": "barchart",
      "query": "// Cost breakdown by cost center tag"
    },
    {
      "title": "Top 10 Most Expensive Resources",
      "type": "table",
      "query": "// Top resources by cost"
    },
    {
      "title": "Idle Resources (Candidates for Optimization)",
      "type": "table",
      "query": "// Idle VMs and storage"
    },
    {
      "title": "Untagged Resources",
      "type": "table",
      "query": "Resources | where isnull(tags.costCenter) | project name, type, resourceGroup"
    },
    {
      "title": "Cost Forecast (Next 30 Days)",
      "type": "timechart",
      "query": "// Forecasted spend based on current trend"
    }
  ]
}
```

---

## Cost Optimization Recommendations

### Quick Wins

| Action | Estimated Savings | Effort |
|--------|------------------|--------|
| Shutdown idle dev VMs | $15K/month | Low |
| Right-size oversized VMs | $8K/month | Medium |
| Delete orphaned disks | $2K/month | Low |
| Reserved instances (prod) | $10K/month | Medium |
| Storage tier optimization | $3K/month | Low |

### Implementation Checklist

```markdown
## FinOps Implementation Checklist

### Immediate (Week 1)
- [ ] Deploy subscription budget with alerts
- [ ] Deploy team-level budgets
- [ ] Enable tag enforcement policy (Audit mode)
- [ ] Configure cost anomaly alerts

### Short-term (Week 2-4)
- [ ] Deploy idle resource detection
- [ ] Configure dev/test auto-shutdown
- [ ] Enable tag enforcement (Deny mode)
- [ ] Generate first cost allocation report

### Ongoing
- [ ] Weekly cost review meetings
- [ ] Monthly optimization recommendations
- [ ] Quarterly reserved instance review
- [ ] Annual budget planning
```

---

## Validation & Testing

### Test Scenarios

1. **Budget Alert Test**
   - Set test budget at $100
   - Trigger 50%, 75%, 100% thresholds
   - Verify notifications received

2. **Tag Enforcement Test**
   - Attempt to create VM without required tags
   - Verify policy blocks creation

3. **Idle Detection Test**
   - Create idle VM (no workload)
   - Wait 7 days
   - Verify appears in idle report

### Success Criteria

| Metric | Before | After | Target |
|--------|--------|-------|--------|
| Budget overrun incidents | Monthly | Never | Zero |
| Time to detect cost spike | 3 weeks | < 24 hours | Same day |
| Untagged resources | 40% | <5% | <5% |
| Idle resource waste | Unknown | $0 | $0 |

---

## Operational Procedures

### Weekly FinOps Review

```markdown
## Weekly FinOps Review - [Date]

### Budget Status
- Subscription MTD: $XX,XXX / $45,000 (XX%)
- Development: $X,XXX / $15,000 (XX%)
- Production: $XX,XXX / $25,000 (XX%)

### Anomalies
- [ ] Any cost spikes this week?
- [ ] New untagged resources?
- [ ] Idle resources identified?

### Optimization Actions
- [ ] VMs to shutdown: [list]
- [ ] Disks to delete: [list]
- [ ] Right-sizing candidates: [list]

### Forecast
- Projected month-end: $XX,XXX
- Variance from budget: +/- $X,XXX
```
