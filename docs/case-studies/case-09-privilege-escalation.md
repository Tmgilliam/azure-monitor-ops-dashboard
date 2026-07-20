# Case Study 9: Privilege Escalation Detection

## Executive Summary

| Attribute | Value |
|-----------|-------|
| **Industry** | Government Contractor |
| **Scale** | 1,200 users |
| **Business Impact** | Potential data breach, 90-day remediation |
| **Root Cause** | No detection of privileged role assignments |
| **Solution** | Real-time IAM monitoring + Sentinel analytics |
| **Implementation Time** | 2-3 days |

---

## Problem Statement

Routine audit discovered a contractor account had been granted Global Administrator for 6 months. No alert was generated when the role was assigned. Audit gap exposed the organization to compliance violations and potential security breach.

### Symptoms
- Privileged role assigned without detection
- No alerting on Azure AD role changes
- Audit logs not being analyzed
- Stale privileged accounts
- No privilege access reviews configured

### Business Impact
- Compliance violation (NIST 800-53)
- 6-month exposure window
- 90-day remediation project
- External audit findings
- Contract penalty risk

---

## Solution Architecture

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                    PRIVILEGE ESCALATION DETECTION                           │
├─────────────────────────────────────────────────────────────────────────────┤
│                                                                              │
│  AZURE AD / ENTRA ID                                                        │
│  ┌─────────────────────────────────────────────────────────────────────┐   │
│  │  ┌─────────────┐    ┌─────────────┐    ┌─────────────┐             │   │
│  │  │ Audit Logs  │    │ Sign-in     │    │ Risky       │             │   │
│  │  │             │───▶│ Logs        │───▶│ Events      │             │   │
│  │  └─────────────┘    └─────────────┘    └─────────────┘             │   │
│  └─────────────────────────────────────────────────────────────────────┘   │
│                                    │                                        │
│                    ┌───────────────┼───────────────┐                       │
│                    ▼               ▼               ▼                       │
│  ┌─────────────────────────────────────────────────────────────────────┐   │
│  │                    LOG ANALYTICS                                     │   │
│  │  ┌─────────────┐    ┌─────────────┐    ┌─────────────┐             │   │
│  │  │ Audit       │    │ SignIn      │    │ AADNon      │             │   │
│  │  │ Logs        │    │ Logs        │    │ Interactive │             │   │
│  │  │             │    │             │    │ UserSignIn  │             │   │
│  │  └─────────────┘    └─────────────┘    └─────────────┘             │   │
│  └─────────────────────────────────────────────────────────────────────┘   │
│                                    │                                        │
│                                    ▼                                        │
│  ┌─────────────────────────────────────────────────────────────────────┐   │
│  │                    MICROSOFT SENTINEL                                │   │
│  │                                                                      │   │
│  │  ┌───────────────────────────────────────────────────────────────┐  │   │
│  │  │                    ANALYTICS RULES                             │  │   │
│  │  │  • Privileged Role Assignment                                  │  │   │
│  │  │  • Unusual Admin Activity                                      │  │   │
│  │  │  • MFA Bypass Detection                                        │  │   │
│  │  │  • Service Principal Elevation                                 │  │   │
│  │  │  • Conditional Access Policy Changes                           │  │   │
│  │  └───────────────────────────────────────────────────────────────┘  │   │
│  │                              │                                       │   │
│  │                              ▼                                       │   │
│  │  ┌───────────────────────────────────────────────────────────────┐  │   │
│  │  │                    AUTOMATED RESPONSE                          │  │   │
│  │  │  • Incident Creation                                           │  │   │
│  │  │  • SOC Notification                                            │  │   │
│  │  │  • Account Quarantine (if high risk)                           │  │   │
│  │  │  • Manager Notification                                        │  │   │
│  │  └───────────────────────────────────────────────────────────────┘  │   │
│  └─────────────────────────────────────────────────────────────────────┘   │
│                                                                              │
└─────────────────────────────────────────────────────────────────────────────┘
```

---

## Implementation Guide

### Phase 1: Azure AD Log Collection (Day 1)

#### Step 1.1: Configure Diagnostic Settings

```bicep
// infra/bicep/modules/security/entra-monitoring.bicep

@description('Log Analytics Workspace ID')
param logAnalyticsWorkspaceId string

@description('Tags')
param tags object

// Diagnostic settings for Azure AD / Entra ID
// Note: This requires Azure AD Premium P1/P2 license
resource entraIdDiagnostics 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = {
  name: 'entra-to-log-analytics'
  scope: tenant()
  properties: {
    workspaceId: logAnalyticsWorkspaceId
    logs: [
      {
        categoryGroup: 'allLogs'
        enabled: true
      }
    ]
  }
}

// If tenant-level not available, use aadiam resource
resource aadDiagnostics 'microsoft.aadiam/diagnosticSettings@2017-04-01' = {
  name: 'aad-to-sentinel'
  properties: {
    workspaceId: logAnalyticsWorkspaceId
    logs: [
      { category: 'AuditLogs', enabled: true, retentionPolicy: { days: 365, enabled: true } }
      { category: 'SignInLogs', enabled: true, retentionPolicy: { days: 365, enabled: true } }
      { category: 'NonInteractiveUserSignInLogs', enabled: true, retentionPolicy: { days: 365, enabled: true } }
      { category: 'ServicePrincipalSignInLogs', enabled: true, retentionPolicy: { days: 365, enabled: true } }
      { category: 'ManagedIdentitySignInLogs', enabled: true, retentionPolicy: { days: 365, enabled: true } }
      { category: 'ProvisioningLogs', enabled: true, retentionPolicy: { days: 365, enabled: true } }
      { category: 'ADFSSignInLogs', enabled: true, retentionPolicy: { days: 365, enabled: true } }
      { category: 'RiskyUsers', enabled: true, retentionPolicy: { days: 365, enabled: true } }
      { category: 'UserRiskEvents', enabled: true, retentionPolicy: { days: 365, enabled: true } }
    ]
  }
}
```

### Phase 2: Sentinel Analytics Rules (Day 1-2)

#### Step 2.1: Privileged Role Assignment Detection

```yaml
# security/sentinel/analytics-rules/privileged-role-assignment.yaml

id: privileged-role-assignment-detection
name: Privileged Azure AD Role Assignment
description: |
  Detects when a user is assigned to a privileged Azure AD role.
  Critical for detecting privilege escalation attempts.
severity: High
status: Available
requiredDataConnectors:
  - connectorId: AzureActiveDirectory
    dataTypes:
      - AuditLogs
queryFrequency: PT5M
queryPeriod: PT5M
triggerOperator: gt
triggerThreshold: 0
tactics:
  - PrivilegeEscalation
  - Persistence
relevantTechniques:
  - T1078.004
  - T1098.001
query: |
  let PrivilegedRoles = dynamic([
    "Global Administrator",
    "Privileged Role Administrator",
    "Security Administrator",
    "Exchange Administrator",
    "SharePoint Administrator",
    "User Administrator",
    "Application Administrator",
    "Cloud Application Administrator",
    "Intune Administrator",
    "Azure AD Joined Device Local Administrator",
    "Privileged Authentication Administrator",
    "Authentication Administrator"
  ]);
  
  AuditLogs
  | where TimeGenerated > ago(5m)
  | where OperationName in ("Add member to role", "Add eligible member to role")
  | where Result == "success"
  | mv-expand TargetResources
  | extend 
      RoleName = tostring(TargetResources.modifiedProperties[0].newValue),
      TargetUser = tostring(TargetResources.userPrincipalName)
  | where RoleName has_any (PrivilegedRoles)
  | extend 
      InitiatedByUser = tostring(InitiatedBy.user.userPrincipalName),
      InitiatedByApp = tostring(InitiatedBy.app.displayName),
      InitiatedByIP = tostring(InitiatedBy.user.ipAddress)
  | project 
      TimeGenerated,
      OperationName,
      RoleName,
      TargetUser,
      InitiatedByUser,
      InitiatedByApp,
      InitiatedByIP,
      CorrelationId,
      AdditionalDetails
  
entityMappings:
  - entityType: Account
    fieldMappings:
      - identifier: FullName
        columnName: TargetUser
  - entityType: Account
    fieldMappings:
      - identifier: FullName
        columnName: InitiatedByUser
  - entityType: IP
    fieldMappings:
      - identifier: Address
        columnName: InitiatedByIP
        
alertDetailsOverride:
  alertDisplayNameFormat: "Privileged Role '{{RoleName}}' assigned to {{TargetUser}}"
  alertDescriptionFormat: |
    A privileged Azure AD role was assigned.
    
    **Role:** {{RoleName}}
    **Target User:** {{TargetUser}}
    **Assigned By:** {{InitiatedByUser}}
    **IP Address:** {{InitiatedByIP}}
    
    Verify this assignment was authorized and follows least privilege principles.
```

#### Step 2.2: Unusual Admin Activity Detection

```yaml
# security/sentinel/analytics-rules/unusual-admin-activity.yaml

id: unusual-admin-activity
name: Unusual Administrative Activity Pattern
description: |
  Detects when a privileged user performs activities outside their normal 
  behavior pattern (time, location, volume).
severity: Medium
status: Available
requiredDataConnectors:
  - connectorId: AzureActiveDirectory
    dataTypes:
      - AuditLogs
      - SigninLogs
queryFrequency: PT1H
queryPeriod: P14D
triggerOperator: gt
triggerThreshold: 0
tactics:
  - PrivilegeEscalation
  - Discovery
query: |
  // Get baseline of normal admin activity times (last 14 days, excluding last hour)
  let BaselineWindow = 14d;
  let CurrentWindow = 1h;
  
  let AdminUsers = AuditLogs
  | where TimeGenerated between (ago(BaselineWindow) .. ago(CurrentWindow))
  | where OperationName has_any ("Add", "Update", "Delete", "Set", "Grant")
  | summarize OperationCount = count() by 
      InitiatedByUser = tostring(InitiatedBy.user.userPrincipalName),
      HourOfDay = hourofday(TimeGenerated)
  | where OperationCount > 5
  | distinct InitiatedByUser;
  
  // Get typical hours for each admin
  let AdminBaseline = AuditLogs
  | where TimeGenerated between (ago(BaselineWindow) .. ago(CurrentWindow))
  | where tostring(InitiatedBy.user.userPrincipalName) in (AdminUsers)
  | extend HourOfDay = hourofday(TimeGenerated)
  | summarize 
      TypicalHours = make_set(HourOfDay),
      AvgDailyOps = count() / 14
    by InitiatedByUser = tostring(InitiatedBy.user.userPrincipalName);
  
  // Detect unusual activity in current window
  AuditLogs
  | where TimeGenerated > ago(CurrentWindow)
  | where tostring(InitiatedBy.user.userPrincipalName) in (AdminUsers)
  | extend 
      InitiatedByUser = tostring(InitiatedBy.user.userPrincipalName),
      HourOfDay = hourofday(TimeGenerated)
  | join kind=inner AdminBaseline on InitiatedByUser
  | where HourOfDay !in (TypicalHours)
  | summarize 
      CurrentOps = count(),
      Operations = make_set(OperationName, 10)
    by InitiatedByUser, HourOfDay, TypicalHours, AvgDailyOps
  | where CurrentOps > AvgDailyOps * 2  // More than 2x normal activity
  | project 
      InitiatedByUser,
      UnusualHour = HourOfDay,
      TypicalHours,
      CurrentOperationCount = CurrentOps,
      AverageDaily = AvgDailyOps,
      SampleOperations = Operations

entityMappings:
  - entityType: Account
    fieldMappings:
      - identifier: FullName
        columnName: InitiatedByUser
```

#### Step 2.3: Service Principal Elevation

```yaml
# security/sentinel/analytics-rules/service-principal-elevation.yaml

id: service-principal-elevation
name: Service Principal Granted Privileged Permissions
description: |
  Detects when a service principal is granted high-privilege API permissions
  or added to a privileged role, which could indicate supply chain compromise.
severity: High
status: Available
requiredDataConnectors:
  - connectorId: AzureActiveDirectory
    dataTypes:
      - AuditLogs
queryFrequency: PT15M
queryPeriod: PT15M
triggerOperator: gt
triggerThreshold: 0
tactics:
  - PrivilegeEscalation
  - Persistence
relevantTechniques:
  - T1098.001
query: |
  let HighPrivilegePermissions = dynamic([
    "Application.ReadWrite.All",
    "Directory.ReadWrite.All",
    "Group.ReadWrite.All",
    "RoleManagement.ReadWrite.Directory",
    "User.ReadWrite.All",
    "Mail.ReadWrite",
    "Sites.FullControl.All"
  ]);
  
  AuditLogs
  | where TimeGenerated > ago(15m)
  | where OperationName in (
      "Add app role assignment to service principal",
      "Add delegated permission grant",
      "Add member to role"
    )
  | where Result == "success"
  | mv-expand TargetResources
  | extend 
      TargetType = tostring(TargetResources.type),
      TargetName = tostring(TargetResources.displayName),
      ModifiedProperties = TargetResources.modifiedProperties
  | where TargetType == "ServicePrincipal"
  | mv-expand ModifiedProperties
  | extend 
      PropertyName = tostring(ModifiedProperties.displayName),
      NewValue = tostring(ModifiedProperties.newValue)
  | where NewValue has_any (HighPrivilegePermissions) 
      or PropertyName == "Role.DisplayName"
  | extend 
      InitiatedByUser = tostring(InitiatedBy.user.userPrincipalName),
      InitiatedByApp = tostring(InitiatedBy.app.displayName)
  | project 
      TimeGenerated,
      OperationName,
      ServicePrincipal = TargetName,
      Permission = NewValue,
      InitiatedByUser,
      InitiatedByApp,
      CorrelationId

entityMappings:
  - entityType: CloudApplication
    fieldMappings:
      - identifier: Name
        columnName: ServicePrincipal
  - entityType: Account
    fieldMappings:
      - identifier: FullName
        columnName: InitiatedByUser
```

### Phase 3: Automated Response (Day 2)

#### Step 3.1: Privilege Escalation Response Playbook

```json
{
  "definition": {
    "$schema": "https://schema.management.azure.com/providers/Microsoft.Logic/schemas/2016-06-01/workflowdefinition.json#",
    "contentVersion": "1.0.0.0",
    "triggers": {
      "Microsoft_Sentinel_incident": {
        "type": "ApiConnectionWebhook",
        "inputs": {
          "host": {
            "connection": {
              "name": "@parameters('$connections')['azuresentinel']['connectionId']"
            }
          },
          "body": {
            "callback_url": "@{listCallbackUrl()}"
          },
          "path": "/incident-creation"
        }
      }
    },
    "actions": {
      "Parse_Incident": {
        "type": "ParseJson",
        "inputs": {
          "content": "@triggerBody()?['object']?['properties']",
          "schema": {}
        }
      },
      "Get_Incident_Entities": {
        "type": "ApiConnection",
        "inputs": {
          "host": {
            "connection": {
              "name": "@parameters('$connections')['azuresentinel']['connectionId']"
            }
          },
          "method": "post",
          "path": "/Incidents/subscriptions/@{encodeURIComponent(triggerBody()?['workspaceInfo']?['SubscriptionId'])}/resourceGroups/@{encodeURIComponent(triggerBody()?['workspaceInfo']?['ResourceGroupName'])}/workspaces/@{encodeURIComponent(triggerBody()?['workspaceId'])}/alerts/@{encodeURIComponent(triggerBody()?['object']?['properties']?['relatedAlertIds'][0])}/entities"
        },
        "runAfter": {
          "Parse_Incident": ["Succeeded"]
        }
      },
      "For_each_Account": {
        "type": "Foreach",
        "foreach": "@body('Get_Incident_Entities')?['Accounts']",
        "actions": {
          "Get_User_Manager": {
            "type": "ApiConnection",
            "inputs": {
              "host": {
                "connection": {
                  "name": "@parameters('$connections')['azuread']['connectionId']"
                }
              },
              "method": "get",
              "path": "/v1.0/users/@{encodeURIComponent(items('For_each_Account')?['AadUserId'])}/manager"
            }
          },
          "Send_Manager_Notification": {
            "type": "ApiConnection",
            "inputs": {
              "host": {
                "connection": {
                  "name": "@parameters('$connections')['office365']['connectionId']"
                }
              },
              "method": "post",
              "path": "/v2/Mail",
              "body": {
                "To": "@{body('Get_User_Manager')?['mail']}",
                "Subject": "SECURITY ALERT: Privileged Role Assignment for @{items('For_each_Account')?['Name']}",
                "Body": "<h2>Privileged Role Assignment Detected</h2><p>A privileged Azure AD role was assigned to a user under your management.</p><p><strong>User:</strong> @{items('For_each_Account')?['Name']}</p><p><strong>Incident:</strong> @{triggerBody()?['object']?['properties']?['title']}</p><p>Please confirm this action was authorized. If not, contact the Security Operations Center immediately.</p>",
                "Importance": "High"
              }
            },
            "runAfter": {
              "Get_User_Manager": ["Succeeded"]
            }
          }
        },
        "runAfter": {
          "Get_Incident_Entities": ["Succeeded"]
        }
      },
      "Post_to_SOC_Channel": {
        "type": "ApiConnection",
        "inputs": {
          "host": {
            "connection": {
              "name": "@parameters('$connections')['teams']['connectionId']"
            }
          },
          "method": "post",
          "path": "/v1.0/teams/@{parameters('SOCTeamId')}/channels/@{parameters('IncidentChannelId')}/messages",
          "body": {
            "body": {
              "contentType": "html",
              "content": "<h3>🚨 Privilege Escalation Alert</h3><p><strong>Incident:</strong> @{triggerBody()?['object']?['properties']?['title']}</p><p><strong>Severity:</strong> @{triggerBody()?['object']?['properties']?['severity']}</p><p><strong>Description:</strong> @{triggerBody()?['object']?['properties']?['description']}</p><p><a href=\"@{triggerBody()?['object']?['properties']?['incidentUrl']}\">View in Sentinel</a></p>"
            }
          }
        },
        "runAfter": {
          "For_each_Account": ["Succeeded"]
        }
      },
      "Add_Incident_Comment": {
        "type": "ApiConnection",
        "inputs": {
          "host": {
            "connection": {
              "name": "@parameters('$connections')['azuresentinel']['connectionId']"
            }
          },
          "method": "post",
          "path": "/Incidents/subscriptions/@{encodeURIComponent(triggerBody()?['workspaceInfo']?['SubscriptionId'])}/resourceGroups/@{encodeURIComponent(triggerBody()?['workspaceInfo']?['ResourceGroupName'])}/workspaces/@{encodeURIComponent(triggerBody()?['workspaceId'])}/incidents/@{encodeURIComponent(triggerBody()?['object']?['name'])}/comments",
          "body": {
            "message": "Automated response executed:\n- Manager notification sent\n- SOC team notified via Teams\n- Incident tagged for review"
          }
        },
        "runAfter": {
          "Post_to_SOC_Channel": ["Succeeded"]
        }
      }
    }
  }
}
```

### Phase 4: Privileged Access Reviews (Day 2-3)

#### Step 4.1: Access Review KQL Queries

```kql
// kql/privileged-access-review.kql

// 1. Current privileged role assignments
let PrivilegedRoles = dynamic([
    "Global Administrator",
    "Privileged Role Administrator",
    "Security Administrator",
    "Exchange Administrator",
    "SharePoint Administrator",
    "User Administrator"
]);

IdentityInfo
| where TimeGenerated > ago(1d)
| mv-expand AssignedRoles
| extend RoleName = tostring(AssignedRoles)
| where RoleName in (PrivilegedRoles)
| summarize 
    Roles = make_set(RoleName),
    LastSeen = max(TimeGenerated)
  by AccountUPN, AccountObjectId
| extend DaysSinceLastActivity = datetime_diff('day', now(), LastSeen)
| project AccountUPN, Roles, LastSeen, DaysSinceLastActivity
| order by DaysSinceLastActivity desc

// 2. Stale privileged accounts (no sign-in > 30 days)
let StaleThreshold = 30d;

let PrivilegedUsers = AuditLogs
| where TimeGenerated > ago(90d)
| where OperationName == "Add member to role"
| where Result == "success"
| mv-expand TargetResources
| extend TargetUser = tostring(TargetResources.userPrincipalName)
| distinct TargetUser;

SigninLogs
| where TimeGenerated > ago(90d)
| where UserPrincipalName in (PrivilegedUsers)
| summarize LastSignIn = max(TimeGenerated) by UserPrincipalName
| extend DaysSinceSignIn = datetime_diff('day', now(), LastSignIn)
| where DaysSinceSignIn > StaleThreshold
| project UserPrincipalName, LastSignIn, DaysSinceSignIn
| order by DaysSinceSignIn desc

// 3. Role assignment changes over time
AuditLogs
| where TimeGenerated > ago(90d)
| where OperationName in ("Add member to role", "Remove member from role")
| mv-expand TargetResources
| extend 
    RoleName = tostring(TargetResources.modifiedProperties[0].newValue),
    TargetUser = tostring(TargetResources.userPrincipalName),
    Action = case(
        OperationName has "Add", "Assigned",
        OperationName has "Remove", "Removed",
        "Unknown"
    )
| summarize Changes = count() by bin(TimeGenerated, 1d), Action
| render timechart

// 4. Privileged operations by user
AuditLogs
| where TimeGenerated > ago(30d)
| where Category == "RoleManagement" or Category == "ApplicationManagement"
| extend InitiatedBy = tostring(InitiatedBy.user.userPrincipalName)
| summarize 
    OperationCount = count(),
    Operations = make_set(OperationName, 20)
  by InitiatedBy
| where OperationCount > 10
| order by OperationCount desc
```

#### Step 4.2: Automated Access Review Report

```python
# scripts/security/generate-access-review.py

import os
from datetime import datetime, timedelta
from azure.identity import DefaultAzureCredential
from azure.monitor.query import LogsQueryClient
from jinja2 import Template
import json

WORKSPACE_ID = os.environ.get("LOG_ANALYTICS_WORKSPACE_ID")

PRIVILEGED_ROLES = [
    "Global Administrator",
    "Privileged Role Administrator", 
    "Security Administrator",
    "Exchange Administrator",
    "SharePoint Administrator",
    "User Administrator",
    "Application Administrator"
]


def generate_access_review_report():
    """Generate privileged access review report."""
    credential = DefaultAzureCredential()
    client = LogsQueryClient(credential)
    
    report_data = {
        "generated_at": datetime.utcnow().isoformat(),
        "review_period": "Last 90 days",
        "privileged_users": [],
        "stale_accounts": [],
        "recent_changes": [],
        "recommendations": []
    }
    
    # Query 1: Current privileged users
    query1 = f"""
    AuditLogs
    | where TimeGenerated > ago(90d)
    | where OperationName == "Add member to role"
    | where Result == "success"
    | mv-expand TargetResources
    | extend 
        RoleName = tostring(TargetResources.modifiedProperties[0].newValue),
        TargetUser = tostring(TargetResources.userPrincipalName)
    | where RoleName has_any ({json.dumps(PRIVILEGED_ROLES)})
    | summarize 
        Roles = make_set(RoleName),
        AssignedOn = min(TimeGenerated)
      by TargetUser
    | project TargetUser, Roles, AssignedOn
    """
    
    result = client.query_workspace(WORKSPACE_ID, query1, timespan=timedelta(days=90))
    
    for row in result.tables[0].rows:
        report_data["privileged_users"].append({
            "user": row[0],
            "roles": row[1],
            "assigned_on": row[2].isoformat() if row[2] else None
        })
    
    # Query 2: Stale accounts (no activity > 30 days)
    query2 = """
    let PrivUsers = AuditLogs
    | where TimeGenerated > ago(90d)
    | where OperationName == "Add member to role"
    | mv-expand TargetResources
    | extend TargetUser = tostring(TargetResources.userPrincipalName)
    | distinct TargetUser;
    
    SigninLogs
    | where TimeGenerated > ago(90d)
    | where UserPrincipalName in (PrivUsers)
    | summarize LastSignIn = max(TimeGenerated) by UserPrincipalName
    | extend DaysSinceSignIn = datetime_diff('day', now(), LastSignIn)
    | where DaysSinceSignIn > 30
    """
    
    result = client.query_workspace(WORKSPACE_ID, query2, timespan=timedelta(days=90))
    
    for row in result.tables[0].rows:
        report_data["stale_accounts"].append({
            "user": row[0],
            "last_signin": row[1].isoformat() if row[1] else None,
            "days_inactive": row[2]
        })
        
        # Add recommendation
        if row[2] > 60:
            report_data["recommendations"].append({
                "severity": "High",
                "user": row[0],
                "recommendation": f"Remove privileged access - inactive for {row[2]} days"
            })
    
    # Generate HTML report
    report_html = generate_html_report(report_data)
    
    # Save report
    report_path = f"/tmp/access-review-{datetime.utcnow().strftime('%Y%m%d')}.html"
    with open(report_path, 'w') as f:
        f.write(report_html)
    
    return report_path


def generate_html_report(data):
    """Generate HTML report from data."""
    template = Template("""
    <!DOCTYPE html>
    <html>
    <head>
        <title>Privileged Access Review Report</title>
        <style>
            body { font-family: Arial, sans-serif; margin: 40px; }
            h1 { color: #333; }
            table { border-collapse: collapse; width: 100%; margin: 20px 0; }
            th, td { border: 1px solid #ddd; padding: 12px; text-align: left; }
            th { background-color: #4CAF50; color: white; }
            tr:nth-child(even) { background-color: #f2f2f2; }
            .high { color: red; font-weight: bold; }
            .medium { color: orange; }
            .low { color: green; }
        </style>
    </head>
    <body>
        <h1>Privileged Access Review Report</h1>
        <p>Generated: {{ generated_at }}</p>
        <p>Review Period: {{ review_period }}</p>
        
        <h2>Summary</h2>
        <ul>
            <li>Privileged Users: {{ privileged_users | length }}</li>
            <li>Stale Accounts: {{ stale_accounts | length }}</li>
            <li>Recommendations: {{ recommendations | length }}</li>
        </ul>
        
        <h2>Privileged Users</h2>
        <table>
            <tr><th>User</th><th>Roles</th><th>Assigned On</th></tr>
            {% for user in privileged_users %}
            <tr>
                <td>{{ user.user }}</td>
                <td>{{ user.roles | join(', ') }}</td>
                <td>{{ user.assigned_on }}</td>
            </tr>
            {% endfor %}
        </table>
        
        <h2>Stale Accounts (Require Review)</h2>
        <table>
            <tr><th>User</th><th>Last Sign-in</th><th>Days Inactive</th></tr>
            {% for account in stale_accounts %}
            <tr>
                <td>{{ account.user }}</td>
                <td>{{ account.last_signin }}</td>
                <td class="{% if account.days_inactive > 60 %}high{% elif account.days_inactive > 30 %}medium{% else %}low{% endif %}">
                    {{ account.days_inactive }}
                </td>
            </tr>
            {% endfor %}
        </table>
        
        <h2>Recommendations</h2>
        <table>
            <tr><th>Severity</th><th>User</th><th>Recommendation</th></tr>
            {% for rec in recommendations %}
            <tr>
                <td class="{{ rec.severity | lower }}">{{ rec.severity }}</td>
                <td>{{ rec.user }}</td>
                <td>{{ rec.recommendation }}</td>
            </tr>
            {% endfor %}
        </table>
    </body>
    </html>
    """)
    
    return template.render(**data)


if __name__ == "__main__":
    report_path = generate_access_review_report()
    print(f"Report generated: {report_path}")
```

---

## Validation & Testing

### Test Scenarios

1. **Role Assignment Detection Test**
   - Assign test user to Security Reader role
   - Verify alert fires within 5 minutes
   - Verify SOC notification received
   - Verify manager notification sent

2. **Stale Account Detection**
   - Run access review query
   - Verify inactive accounts identified
   - Test recommendation workflow

### Success Criteria

| Metric | Target | Measurement |
|--------|--------|-------------|
| Detection Time | < 5 minutes | Role assignment to alert |
| Coverage | 100% | All privileged roles monitored |
| False Positive Rate | < 10% | False alerts / total |
| Review Completion | Monthly | Access reviews completed |

---

## Operational Procedures

### Weekly Privileged Access Review

```kql
// Weekly privileged access summary
AuditLogs
| where TimeGenerated > ago(7d)
| where OperationName in ("Add member to role", "Remove member from role")
| mv-expand TargetResources
| extend 
    RoleName = tostring(TargetResources.modifiedProperties[0].newValue),
    TargetUser = tostring(TargetResources.userPrincipalName),
    InitiatedBy = tostring(InitiatedBy.user.userPrincipalName)
| summarize 
    Assignments = countif(OperationName has "Add"),
    Removals = countif(OperationName has "Remove")
  by RoleName
| order by Assignments desc
```

### Monthly Access Certification Checklist

```markdown
## Monthly Privileged Access Certification

### Pre-Review
- [ ] Generate access review report
- [ ] Identify all privileged users
- [ ] Check for stale accounts

### Review Steps
- [ ] Verify each privileged assignment is justified
- [ ] Confirm manager approval on file
- [ ] Check for separation of duties violations
- [ ] Review service principal permissions

### Post-Review Actions
- [ ] Remove unjustified access
- [ ] Document exceptions
- [ ] Update access request records
- [ ] Report to compliance team
```
