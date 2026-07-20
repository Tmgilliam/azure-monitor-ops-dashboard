# Case Study 3: Alert Fatigue Reduction

## Executive Summary

| Attribute | Value |
|-----------|-------|
| **Industry** | Retail |
| **Scale** | 1,200 VMs |
| **Business Impact** | $890K Black Friday loss, 47-min MTTA |
| **Root Cause** | No alert prioritization, single notification channel |
| **Solution** | Intelligent classification + tiered routing |
| **Implementation Time** | 3-4 days |

---

## Problem Statement

NOC team received 3,400 alerts per day. Critical alerts were buried in noise. Mean time to acknowledge (MTTA) was 47 minutes. A major database failure went unnoticed for 2 hours during Black Friday, causing $890K in lost sales.

### Symptoms
- 3,400+ alerts per day
- Critical alerts lost in noise
- 47-minute mean time to acknowledge
- Team ignoring most alerts
- No correlation between related alerts

### Business Impact
- $890K Black Friday revenue loss
- NOC team burnout and turnover
- SLA violations
- Customer complaints

---

## Solution Architecture

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                      INTELLIGENT ALERT MANAGEMENT                            │
├─────────────────────────────────────────────────────────────────────────────┤
│                                                                              │
│  ┌─────────────┐    ┌──────────────────────────────────────────────────┐   │
│  │ Raw Alerts  │    │             ALERT PROCESSOR                       │   │
│  │ (3,400/day) │───▶│  ┌────────────┐  ┌────────────┐  ┌────────────┐  │   │
│  └─────────────┘    │  │ Enrichment │─▶│ Classifi-  │─▶│ Correlation│  │   │
│                     │  │            │  │ cation     │  │            │  │   │
│                     │  └────────────┘  └────────────┘  └────────────┘  │   │
│                     └──────────────────────────┬───────────────────────┘   │
│                                                │                            │
│                    ┌───────────────────────────┼───────────────────────┐   │
│                    │                           │                        │   │
│                    ▼                           ▼                        ▼   │
│  ┌──────────────────────┐  ┌──────────────────────┐  ┌────────────────────┐│
│  │        P1/P2         │  │        P3/P4         │  │       P5          ││
│  │  (Critical/High)     │  │   (Medium/Low)       │  │    (Info)         ││
│  │  ~50 alerts/day      │  │  ~300 alerts/day     │  │  Suppressed       ││
│  └──────────┬───────────┘  └──────────┬───────────┘  └────────────────────┘│
│             │                         │                                     │
│             ▼                         ▼                                     │
│  ┌──────────────────────┐  ┌──────────────────────┐                        │
│  │ • PagerDuty          │  │ • Email              │                        │
│  │ • SMS                │  │ • Teams Channel      │                        │
│  │ • Teams (Urgent)     │  │                      │                        │
│  │ • Voice Call         │  │                      │                        │
│  │ • Auto-Remediation   │  │                      │                        │
│  └──────────────────────┘  └──────────────────────┘                        │
│                                                                              │
│  ┌──────────────────────────────────────────────────────────────────────┐  │
│  │                        CORRELATION ENGINE                             │  │
│  │  • Group related alerts (same resource/time window)                   │  │
│  │  • Suppress duplicates                                                │  │
│  │  • Identify root cause vs symptom                                     │  │
│  │  • Create incident bundles                                            │  │
│  └──────────────────────────────────────────────────────────────────────┘  │
│                                                                              │
└─────────────────────────────────────────────────────────────────────────────┘
```

---

## Implementation Guide

### Phase 1: Alert Classification System (Day 1)

#### Step 1.1: Define Classification Rules

```python
# Update src/functions/alert-processor/function_app.py

CLASSIFICATION_RULES = {
    # Severity mapping
    "severity_map": {
        "Sev0": {"priority": "P1", "escalate": True, "auto_remediate": True},
        "Sev1": {"priority": "P2", "escalate": True, "auto_remediate": True},
        "Sev2": {"priority": "P3", "escalate": False, "auto_remediate": False},
        "Sev3": {"priority": "P4", "escalate": False, "auto_remediate": False},
        "Sev4": {"priority": "P5", "escalate": False, "auto_remediate": False},
    },
    
    # Resource criticality overrides
    "critical_resources": {
        "patterns": [
            "*-prod-db-*",
            "*-payment-*",
            "*-checkout-*",
            "*-inventory-*",
        ],
        "priority_boost": 1,  # Boost priority by 1 level
    },
    
    # Time-based adjustments
    "business_hours": {
        "peak_hours": ["09:00-21:00"],  # Retail peak
        "peak_days": ["Friday", "Saturday", "Sunday"],
        "priority_boost_during_peak": 1,
    },
    
    # Auto-remediation patterns
    "auto_remediate_patterns": [
        {"pattern": "cpu-anomaly", "action": "diagnose"},
        {"pattern": "memory-leak", "action": "restart_service"},
        {"pattern": "disk-space", "action": "cleanup"},
        {"pattern": "service-health", "action": "restart_service"},
        {"pattern": "heartbeat-lost", "action": "restart_vm"},
    ],
    
    # Suppression rules
    "suppress_patterns": [
        {"pattern": "test-*", "action": "suppress"},
        {"pattern": "*-dev-*", "priority": "P5"},
        {"pattern": "maintenance-window", "action": "suppress"},
    ],
}

def classify_alert(alert_data: dict) -> dict:
    """
    Classify alert with intelligent prioritization.
    """
    essentials = alert_data.get("data", {}).get("essentials", {})
    severity = essentials.get("severity", "Sev4")
    alert_rule = essentials.get("alertRule", "")
    resource_id = essentials.get("alertTargetIDs", [""])[0]
    fired_time = essentials.get("firedDateTime", "")
    
    # Base classification from severity
    base = CLASSIFICATION_RULES["severity_map"].get(severity, {
        "priority": "P5", "escalate": False, "auto_remediate": False
    })
    
    classification = {
        "severity": severity,
        "priority": base["priority"],
        "escalate": base["escalate"],
        "auto_remediate": base["auto_remediate"],
        "notify_channels": ["email"],
        "suppressed": False,
        "correlation_key": None,
    }
    
    # Check for critical resource boost
    for pattern in CLASSIFICATION_RULES["critical_resources"]["patterns"]:
        if fnmatch.fnmatch(resource_id.lower(), pattern.lower()):
            classification["priority"] = boost_priority(
                classification["priority"],
                CLASSIFICATION_RULES["critical_resources"]["priority_boost"]
            )
            classification["escalate"] = True
            break
    
    # Check for suppression
    for rule in CLASSIFICATION_RULES["suppress_patterns"]:
        if fnmatch.fnmatch(resource_id.lower(), rule["pattern"].lower()):
            if rule.get("action") == "suppress":
                classification["suppressed"] = True
            elif rule.get("priority"):
                classification["priority"] = rule["priority"]
    
    # Set notification channels based on priority
    classification["notify_channels"] = get_channels_for_priority(
        classification["priority"]
    )
    
    # Set auto-remediation action
    for rule in CLASSIFICATION_RULES["auto_remediate_patterns"]:
        if rule["pattern"] in alert_rule.lower():
            classification["auto_remediate"] = True
            classification["remediation_action"] = rule["action"]
            break
    
    # Generate correlation key
    classification["correlation_key"] = generate_correlation_key(
        resource_id, alert_rule, fired_time
    )
    
    return classification


def boost_priority(current: str, levels: int) -> str:
    """Boost priority by N levels (P5 -> P4 -> P3 etc.)"""
    priorities = ["P1", "P2", "P3", "P4", "P5"]
    current_idx = priorities.index(current)
    new_idx = max(0, current_idx - levels)
    return priorities[new_idx]


def get_channels_for_priority(priority: str) -> list:
    """Get notification channels based on priority."""
    channels = {
        "P1": ["pagerduty", "sms", "voice", "teams_urgent", "email"],
        "P2": ["pagerduty", "sms", "teams_urgent", "email"],
        "P3": ["teams", "email"],
        "P4": ["email"],
        "P5": [],  # Suppressed or logged only
    }
    return channels.get(priority, ["email"])


def generate_correlation_key(resource_id: str, alert_rule: str, fired_time: str) -> str:
    """Generate key for correlating related alerts."""
    # Extract resource group and resource name
    parts = resource_id.split("/")
    rg = parts[4] if len(parts) > 4 else ""
    resource = parts[-1] if parts else ""
    
    # Round time to 5-minute window
    if fired_time:
        dt = datetime.fromisoformat(fired_time.replace("Z", "+00:00"))
        window = dt.replace(minute=(dt.minute // 5) * 5, second=0, microsecond=0)
        time_key = window.isoformat()
    else:
        time_key = ""
    
    return f"{rg}:{resource}:{time_key}"
```

### Phase 2: Tiered Action Groups (Day 2)

#### Step 2.1: Create Priority-Based Action Groups

```bicep
// Add to infra/bicep/modules/monitoring/observability-stack.bicep

// P1 - Critical: All channels, immediate response
resource actionGroupP1 'Microsoft.Insights/actionGroups@2023-09-01-preview' = {
  name: 'ag-${namingPrefix}-p1-critical'
  location: 'global'
  tags: union(tags, { priority: 'P1' })
  properties: {
    groupShortName: 'P1Critical'
    enabled: true
    emailReceivers: [
      {
        name: 'NOC-Critical'
        emailAddress: 'noc-critical@example.com'
        useCommonAlertSchema: true
      }
      {
        name: 'Management'
        emailAddress: 'it-management@example.com'
        useCommonAlertSchema: true
      }
    ]
    smsReceivers: [
      { name: 'OnCall-Primary', countryCode: '1', phoneNumber: '5551234567' }
      { name: 'OnCall-Secondary', countryCode: '1', phoneNumber: '5551234568' }
    ]
    voiceReceivers: [
      { name: 'OnCall-Voice', countryCode: '1', phoneNumber: '5551234567' }
    ]
    webhookReceivers: [
      {
        name: 'PagerDuty-Critical'
        serviceUri: 'https://events.pagerduty.com/integration/critical/enqueue'
        useCommonAlertSchema: true
      }
    ]
    azureAppPushReceivers: [
      { name: 'NOC-Mobile', emailAddress: 'noc-mobile@example.com' }
    ]
  }
}

// P2 - High: PagerDuty + SMS + Teams
resource actionGroupP2 'Microsoft.Insights/actionGroups@2023-09-01-preview' = {
  name: 'ag-${namingPrefix}-p2-high'
  location: 'global'
  tags: union(tags, { priority: 'P2' })
  properties: {
    groupShortName: 'P2High'
    enabled: true
    emailReceivers: [
      {
        name: 'NOC-Team'
        emailAddress: 'noc-alerts@example.com'
        useCommonAlertSchema: true
      }
    ]
    smsReceivers: [
      { name: 'OnCall-Primary', countryCode: '1', phoneNumber: '5551234567' }
    ]
    webhookReceivers: [
      {
        name: 'PagerDuty-High'
        serviceUri: 'https://events.pagerduty.com/integration/high/enqueue'
        useCommonAlertSchema: true
      }
      {
        name: 'Teams-Urgent'
        serviceUri: 'https://outlook.office.com/webhook/urgent-alerts'
        useCommonAlertSchema: true
      }
    ]
  }
}

// P3 - Medium: Teams + Email
resource actionGroupP3 'Microsoft.Insights/actionGroups@2023-09-01-preview' = {
  name: 'ag-${namingPrefix}-p3-medium'
  location: 'global'
  tags: union(tags, { priority: 'P3' })
  properties: {
    groupShortName: 'P3Medium'
    enabled: true
    emailReceivers: [
      {
        name: 'NOC-Team'
        emailAddress: 'noc-alerts@example.com'
        useCommonAlertSchema: true
      }
    ]
    webhookReceivers: [
      {
        name: 'Teams-Channel'
        serviceUri: 'https://outlook.office.com/webhook/alerts-channel'
        useCommonAlertSchema: true
      }
    ]
  }
}

// P4 - Low: Email only
resource actionGroupP4 'Microsoft.Insights/actionGroups@2023-09-01-preview' = {
  name: 'ag-${namingPrefix}-p4-low'
  location: 'global'
  tags: union(tags, { priority: 'P4' })
  properties: {
    groupShortName: 'P4Low'
    enabled: true
    emailReceivers: [
      {
        name: 'NOC-Batch'
        emailAddress: 'noc-batch-alerts@example.com'
        useCommonAlertSchema: true
      }
    ]
  }
}
```

### Phase 3: Alert Correlation (Day 2-3)

#### Step 3.1: Correlation Logic in Function App

```python
# Add to src/functions/alert-processor/function_app.py

from collections import defaultdict
from datetime import datetime, timedelta
import hashlib

# In-memory correlation cache (use Redis in production)
correlation_cache = defaultdict(list)
CORRELATION_WINDOW_MINUTES = 5

async def correlate_alerts(alert: dict, classification: dict) -> dict:
    """
    Correlate related alerts and identify root cause.
    """
    correlation_key = classification["correlation_key"]
    alert_id = alert.get("data", {}).get("essentials", {}).get("alertId", "")
    fired_time = alert.get("data", {}).get("essentials", {}).get("firedDateTime", "")
    
    # Check for existing correlated alerts
    correlated = correlation_cache.get(correlation_key, [])
    
    if correlated:
        # This is a correlated alert
        first_alert = correlated[0]
        
        # Determine if this is root cause or symptom
        is_root_cause = determine_root_cause(alert, first_alert)
        
        return {
            "is_correlated": True,
            "correlation_id": first_alert["correlation_id"],
            "is_root_cause": is_root_cause,
            "related_alerts": len(correlated),
            "first_alert_id": first_alert["alert_id"],
            "suppress_notification": not is_root_cause,  # Only notify for root cause
        }
    else:
        # First alert in correlation window
        correlation_id = hashlib.md5(
            f"{correlation_key}:{fired_time}".encode()
        ).hexdigest()[:12]
        
        correlation_cache[correlation_key].append({
            "alert_id": alert_id,
            "correlation_id": correlation_id,
            "fired_time": fired_time,
            "alert_rule": alert.get("data", {}).get("essentials", {}).get("alertRule", ""),
        })
        
        # Schedule cache cleanup
        asyncio.create_task(cleanup_correlation_cache(
            correlation_key, 
            CORRELATION_WINDOW_MINUTES
        ))
        
        return {
            "is_correlated": False,
            "correlation_id": correlation_id,
            "is_root_cause": True,
            "related_alerts": 1,
            "suppress_notification": False,
        }


def determine_root_cause(current: dict, first: dict) -> bool:
    """
    Determine if current alert is root cause or symptom.
    
    Heuristics:
    - Infrastructure alerts > Application alerts
    - Network alerts > Service alerts
    - First alert is usually root cause
    """
    current_rule = current.get("data", {}).get("essentials", {}).get("alertRule", "").lower()
    first_rule = first.get("alert_rule", "").lower()
    
    # Infrastructure patterns (likely root cause)
    infra_patterns = ["network", "firewall", "dns", "disk", "cpu", "memory", "heartbeat"]
    
    # Application patterns (likely symptom)
    app_patterns = ["latency", "error-rate", "availability", "response-time"]
    
    current_is_infra = any(p in current_rule for p in infra_patterns)
    first_is_infra = any(p in first_rule for p in infra_patterns)
    
    if current_is_infra and not first_is_infra:
        return True  # Infrastructure alert supersedes app alert
    
    return False  # First alert remains root cause


async def cleanup_correlation_cache(key: str, minutes: int):
    """Remove correlation key after window expires."""
    await asyncio.sleep(minutes * 60)
    if key in correlation_cache:
        del correlation_cache[key]
```

### Phase 4: Alert Suppression Rules (Day 3)

#### Step 4.1: Implement Suppression Logic

```bicep
// Alert Processing Rule for suppression during maintenance

resource maintenanceSuppressionRule 'Microsoft.AlertsManagement/actionRules@2023-05-01-preview' = {
  name: 'ar-${namingPrefix}-maintenance-suppression'
  location: 'global'
  tags: tags
  properties: {
    description: 'Suppress alerts during scheduled maintenance windows'
    enabled: true
    scopes: [subscription().id]
    conditions: [
      {
        field: 'TargetResourceGroup'
        operator: 'Contains'
        values: ['rg-${namingPrefix}']
      }
    ]
    schedule: {
      effectiveFrom: '2024-01-01T00:00:00Z'
      timeZone: 'Eastern Standard Time'
      recurrences: [
        {
          recurrenceType: 'Weekly'
          startTime: '02:00:00'
          endTime: '04:00:00'
          daysOfWeek: ['Sunday']
        }
      ]
    }
    actions: [
      {
        actionType: 'RemoveAllActionGroups'
      }
    ]
  }
}

// Suppression for non-production environments outside business hours
resource devSuppressionRule 'Microsoft.AlertsManagement/actionRules@2023-05-01-preview' = {
  name: 'ar-${namingPrefix}-dev-after-hours'
  location: 'global'
  tags: tags
  properties: {
    description: 'Suppress dev/test alerts outside business hours'
    enabled: true
    scopes: [subscription().id]
    conditions: [
      {
        field: 'TargetResourceGroup'
        operator: 'Contains'
        values: ['rg-ops-platform-dev', 'rg-ops-platform-test']
      }
    ]
    schedule: {
      effectiveFrom: '2024-01-01T00:00:00Z'
      timeZone: 'Eastern Standard Time'
      recurrences: [
        {
          recurrenceType: 'Daily'
          startTime: '18:00:00'
          endTime: '08:00:00'
        }
      ]
    }
    actions: [
      {
        actionType: 'RemoveAllActionGroups'
      }
    ]
  }
}
```

### Phase 5: NOC Dashboard (Day 3-4)

#### Step 5.1: Alert Management Workbook

```json
{
  "name": "NOC Alert Dashboard",
  "panels": [
    {
      "title": "Active Alerts by Priority",
      "type": "piechart",
      "query": "AlertsManagementResources | where type == 'microsoft.alertsmanagement/alerts' | where properties.essentials.monitorCondition == 'Fired' | extend priority = case(properties.essentials.severity == 'Sev0', 'P1', properties.essentials.severity == 'Sev1', 'P2', properties.essentials.severity == 'Sev2', 'P3', properties.essentials.severity == 'Sev3', 'P4', 'P5') | summarize count() by priority"
    },
    {
      "title": "Alert Trend (24h)",
      "type": "timechart",
      "query": "AlertsManagementResources | where properties.essentials.startDateTime > ago(24h) | summarize count() by bin(todatetime(properties.essentials.startDateTime), 1h)"
    },
    {
      "title": "P1/P2 Alerts Requiring Attention",
      "type": "table",
      "query": "AlertsManagementResources | where properties.essentials.severity in ('Sev0', 'Sev1') | where properties.essentials.monitorCondition == 'Fired' | project AlertName=properties.essentials.alertRule, Severity=properties.essentials.severity, Resource=properties.essentials.targetResourceName, FiredTime=properties.essentials.startDateTime | order by FiredTime desc"
    },
    {
      "title": "MTTA by Priority (Last 7 Days)",
      "type": "barchart",
      "query": "// Calculate mean time to acknowledge"
    },
    {
      "title": "Correlated Incident Groups",
      "type": "table",
      "query": "// Show correlated alert bundles"
    }
  ]
}
```

---

## Metrics & KPIs

### Before vs After

| Metric | Before | After | Improvement |
|--------|--------|-------|-------------|
| Alerts per day | 3,400 | ~350 actionable | 90% reduction |
| P1/P2 alerts per day | Unknown (buried) | ~50 | Visible |
| MTTA | 47 minutes | 5 minutes | 89% faster |
| MTTR | 4+ hours | 45 minutes | 81% faster |
| False positive rate | ~60% | <10% | 83% reduction |
| NOC team satisfaction | 2/10 | 8/10 | 300% increase |

### Alert Volume Targets

```
┌─────────────────────────────────────────────────────────┐
│           TARGET ALERT DISTRIBUTION                      │
├─────────────────────────────────────────────────────────┤
│                                                          │
│  P1 (Critical)  │████░░░░░░░░░░░░░░░░│  ~10/day  (3%)  │
│  P2 (High)      │████████░░░░░░░░░░░░│  ~40/day  (12%) │
│  P3 (Medium)    │████████████████░░░░│  ~150/day (43%) │
│  P4 (Low)       │████████████████████│  ~150/day (43%) │
│  P5 (Suppressed)│ (logged only)      │  ~3,050/day     │
│                                                          │
│  Total Actionable: ~350/day                             │
│  Total Suppressed: ~3,050/day                           │
│                                                          │
└─────────────────────────────────────────────────────────┘
```

---

## Validation & Testing

### Test Scenarios

1. **Priority Classification Test**
   - Fire test alert for production DB
   - Verify P1 classification and all channels activated

2. **Correlation Test**
   - Fire 5 related alerts within 5 minutes
   - Verify only 1 notification sent with correlation ID

3. **Suppression Test**
   - Fire alert during maintenance window
   - Verify alert logged but not notified

4. **Business Hours Boost Test**
   - Fire same alert during peak vs off-peak
   - Verify priority boost during peak hours

---

## Operational Procedures

### Daily NOC Standup Checklist

```markdown
## NOC Daily Review - [Date]

### Active P1/P2 Alerts
- [ ] All P1 alerts acknowledged within 5 minutes
- [ ] All P2 alerts acknowledged within 15 minutes
- [ ] No alerts older than 1 hour without update

### Alert Trends
- [ ] Alert volume within normal range
- [ ] No new alert patterns emerging
- [ ] Correlation working effectively

### Action Items
- [ ] Review and tune any noisy alerts
- [ ] Update suppression rules if needed
- [ ] Document any new runbook requirements
```
