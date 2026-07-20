# Case Study 6: Security Breach Prevention

## Executive Summary

| Attribute | Value |
|-----------|-------|
| **Industry** | E-commerce |
| **Scale** | 350 VMs |
| **Business Impact** | 2.1M customer records exposed |
| **Root Cause** | Storage account with public blob access |
| **Solution** | Private endpoints + network policies + threat detection |
| **Implementation Time** | 3-4 days |

---

## Problem Statement

Attacker accessed customer PII through a storage account with public blob access enabled. Breach affected 2.1M records. Root cause analysis showed the storage account was deployed by a developer bypassing standard templates.

### Symptoms
- Storage account with public access enabled
- No private endpoint configured
- No network restrictions
- No activity monitoring
- Deployed outside standard IaC process

### Business Impact
- 2.1M customer records exposed
- $5M+ in breach response costs
- Regulatory fines (GDPR, PCI-DSS)
- Reputational damage
- Customer trust erosion

---

## Solution Architecture

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                     ZERO-TRUST SECURITY ARCHITECTURE                         │
├─────────────────────────────────────────────────────────────────────────────┤
│                                                                              │
│  ┌─────────────────────────────────────────────────────────────────────┐   │
│  │                    PREVENTIVE CONTROLS                               │   │
│  │  ┌─────────────┐    ┌─────────────┐    ┌─────────────┐             │   │
│  │  │   Azure     │    │   Private   │    │   Network   │             │   │
│  │  │   Policy    │───▶│  Endpoints  │───▶│   Firewall  │             │   │
│  │  │   (Deny)    │    │             │    │             │             │   │
│  │  └─────────────┘    └─────────────┘    └─────────────┘             │   │
│  └─────────────────────────────────────────────────────────────────────┘   │
│                                    │                                        │
│                                    ▼                                        │
│  ┌─────────────────────────────────────────────────────────────────────┐   │
│  │                    DETECTIVE CONTROLS                                │   │
│  │  ┌─────────────┐    ┌─────────────┐    ┌─────────────┐             │   │
│  │  │  Defender   │    │  Sentinel   │    │   Activity  │             │   │
│  │  │  for Cloud  │    │  Analytics  │    │   Logs      │             │   │
│  │  └─────────────┘    └─────────────┘    └─────────────┘             │   │
│  └─────────────────────────────────────────────────────────────────────┘   │
│                                    │                                        │
│                                    ▼                                        │
│  ┌─────────────────────────────────────────────────────────────────────┐   │
│  │                    RESPONSIVE CONTROLS                               │   │
│  │  ┌─────────────┐    ┌─────────────┐    ┌─────────────┐             │   │
│  │  │   Auto      │    │  Incident   │    │  Forensics  │             │   │
│  │  │  Response   │    │  Workflow   │    │  Collection │             │   │
│  │  └─────────────┘    └─────────────┘    └─────────────┘             │   │
│  └─────────────────────────────────────────────────────────────────────┘   │
│                                                                              │
└─────────────────────────────────────────────────────────────────────────────┘
```

---

## Implementation Guide

### Phase 1: Deny Public Access Policies (Day 1)

#### Step 1.1: Deny Public Blob Access Policy

```bicep
// policies/azure-policy/deny-public-storage.bicep

resource denyPublicBlobPolicy 'Microsoft.Authorization/policyDefinitions@2023-04-01' = {
  name: 'deny-storage-public-access'
  properties: {
    displayName: 'Deny public blob access on storage accounts'
    description: 'Storage accounts must not allow public blob access to prevent data exposure'
    policyType: 'Custom'
    mode: 'All'
    metadata: {
      version: '2.0.0'
      category: 'Storage'
      securityControl: 'Data Protection'
    }
    parameters: {
      effect: {
        type: 'String'
        allowedValues: ['Audit', 'Deny', 'Disabled']
        defaultValue: 'Deny'
      }
    }
    policyRule: {
      if: {
        allOf: [
          {
            field: 'type'
            equals: 'Microsoft.Storage/storageAccounts'
          }
          {
            field: 'Microsoft.Storage/storageAccounts/allowBlobPublicAccess'
            equals: true
          }
        ]
      }
      then: {
        effect: '[parameters(\'effect\')]'
      }
    }
  }
}
```

#### Step 1.2: Require Private Endpoints Policy

```bicep
resource requirePrivateEndpointPolicy 'Microsoft.Authorization/policyDefinitions@2023-04-01' = {
  name: 'require-private-endpoints-paas'
  properties: {
    displayName: 'Require private endpoints for PaaS services'
    description: 'PaaS services must use private endpoints for secure connectivity'
    policyType: 'Custom'
    mode: 'Indexed'
    metadata: {
      version: '1.0.0'
      category: 'Network'
      securityControl: 'Network Security'
    }
    parameters: {
      effect: {
        type: 'String'
        allowedValues: ['Audit', 'Deny', 'Disabled']
        defaultValue: 'Deny'
      }
    }
    policyRule: {
      if: {
        allOf: [
          {
            field: 'type'
            in: [
              'Microsoft.Storage/storageAccounts'
              'Microsoft.KeyVault/vaults'
              'Microsoft.Sql/servers'
              'Microsoft.DocumentDB/databaseAccounts'
              'Microsoft.CognitiveServices/accounts'
            ]
          }
          {
            anyOf: [
              {
                field: 'Microsoft.Storage/storageAccounts/publicNetworkAccess'
                notEquals: 'Disabled'
              }
              {
                field: 'Microsoft.KeyVault/vaults/publicNetworkAccess'
                notEquals: 'Disabled'
              }
              {
                field: 'Microsoft.Sql/servers/publicNetworkAccess'
                notEquals: 'Disabled'
              }
            ]
          }
        ]
      }
      then: {
        effect: '[parameters(\'effect\')]'
      }
    }
  }
}
```

### Phase 2: Secure Storage Configuration (Day 1-2)

#### Step 2.1: Hardened Storage Account Template

```bicep
// infra/bicep/modules/storage/secure-storage.bicep

@description('Storage account name')
param storageAccountName string

@description('Location')
param location string

@description('VNet ID for private endpoint')
param vnetId string

@description('Subnet ID for private endpoint')
param subnetId string

@description('Tags')
param tags object

resource storageAccount 'Microsoft.Storage/storageAccounts@2023-05-01' = {
  name: storageAccountName
  location: location
  tags: tags
  kind: 'StorageV2'
  sku: {
    name: 'Standard_GRS'
  }
  properties: {
    // Disable ALL public access
    allowBlobPublicAccess: false
    publicNetworkAccess: 'Disabled'
    
    // Disable shared key access (force Azure AD)
    allowSharedKeyAccess: false
    defaultToOAuthAuthentication: true
    
    // Minimum TLS version
    minimumTlsVersion: 'TLS1_2'
    supportsHttpsTrafficOnly: true
    
    // Network restrictions
    networkAcls: {
      defaultAction: 'Deny'
      bypass: 'None'  // No exceptions, even for Azure services
      ipRules: []
      virtualNetworkRules: []
    }
    
    // Encryption
    encryption: {
      services: {
        blob: { enabled: true, keyType: 'Account' }
        file: { enabled: true, keyType: 'Account' }
        table: { enabled: true, keyType: 'Account' }
        queue: { enabled: true, keyType: 'Account' }
      }
      keySource: 'Microsoft.Storage'
      requireInfrastructureEncryption: true  // Double encryption
    }
    
    // Soft delete and versioning
    isSftpEnabled: false
    isHnsEnabled: false
    isLocalUserEnabled: false
  }
}

// Blob service configuration
resource blobService 'Microsoft.Storage/storageAccounts/blobServices@2023-05-01' = {
  parent: storageAccount
  name: 'default'
  properties: {
    deleteRetentionPolicy: {
      enabled: true
      days: 30
    }
    containerDeleteRetentionPolicy: {
      enabled: true
      days: 30
    }
    changeFeed: {
      enabled: true
      retentionInDays: 90
    }
    isVersioningEnabled: true
  }
}

// Private endpoint
resource privateEndpoint 'Microsoft.Network/privateEndpoints@2024-01-01' = {
  name: 'pe-${storageAccountName}'
  location: location
  tags: tags
  properties: {
    subnet: {
      id: subnetId
    }
    privateLinkServiceConnections: [
      {
        name: 'plsc-${storageAccountName}-blob'
        properties: {
          privateLinkServiceId: storageAccount.id
          groupIds: ['blob']
        }
      }
    ]
  }
}

// Diagnostic settings
resource diagnostics 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = {
  name: 'diag-${storageAccountName}'
  scope: storageAccount
  properties: {
    logs: [
      {
        categoryGroup: 'allLogs'
        enabled: true
      }
      {
        categoryGroup: 'audit'
        enabled: true
      }
    ]
    metrics: [
      {
        category: 'Transaction'
        enabled: true
      }
      {
        category: 'Capacity'
        enabled: true
      }
    ]
  }
}

output storageAccountId string = storageAccount.id
output privateEndpointId string = privateEndpoint.id
```

### Phase 3: Threat Detection (Day 2)

#### Step 3.1: Defender for Storage Configuration

```bicep
// Enable Defender for Storage with all features

resource defenderForStorage 'Microsoft.Security/pricings@2024-01-01' = {
  name: 'StorageAccounts'
  properties: {
    pricingTier: 'Standard'
    subPlan: 'DefenderForStorageV2'
    extensions: [
      {
        name: 'OnUploadMalwareScanning'
        isEnabled: 'True'
        additionalExtensionProperties: {
          CapGBPerMonthPerStorageAccount: '5000'
        }
      }
      {
        name: 'SensitiveDataDiscovery'
        isEnabled: 'True'
      }
    ]
  }
}
```

#### Step 3.2: Sentinel Analytics Rules for Storage

```yaml
# security/sentinel/storage-analytics-rules.yaml

rules:
  - name: Suspicious Anonymous Blob Access Attempt
    description: Detects attempts to access blobs anonymously
    severity: High
    enabled: true
    query: |
      StorageBlobLogs
      | where AuthenticationType == "Anonymous"
      | where StatusCode in (200, 206)  // Successful access
      | summarize 
          AccessCount = count(),
          DistinctBlobs = dcount(Uri),
          DataTransferMB = sum(ResponseBodySize) / 1048576
        by CallerIpAddress, AccountName, bin(TimeGenerated, 1h)
      | where AccessCount > 100 or DataTransferMB > 100
    queryFrequency: PT15M
    queryPeriod: PT1H
    triggerOperator: GreaterThan
    triggerThreshold: 0
    tactics:
      - Collection
      - Exfiltration
    techniques:
      - T1530

  - name: Mass Blob Download
    description: Detects large-scale blob downloads indicating possible data exfiltration
    severity: High
    enabled: true
    query: |
      StorageBlobLogs
      | where OperationName == "GetBlob"
      | where StatusCode == 200
      | summarize 
          DownloadCount = count(),
          TotalSizeMB = sum(ResponseBodySize) / 1048576,
          DistinctBlobs = dcount(Uri)
        by CallerIpAddress, UserAgentHeader, bin(TimeGenerated, 15m)
      | where DownloadCount > 1000 or TotalSizeMB > 1000
      | extend AlertContext = bag_pack(
          "ipAddress", CallerIpAddress,
          "downloadCount", DownloadCount,
          "dataSizeMB", round(TotalSizeMB, 2)
        )
    queryFrequency: PT15M
    queryPeriod: PT1H
    triggerOperator: GreaterThan
    triggerThreshold: 0
    tactics:
      - Exfiltration
    techniques:
      - T1537

  - name: Storage Account Public Access Enabled
    description: Detects when public blob access is enabled on a storage account
    severity: Critical
    enabled: true
    query: |
      AzureActivity
      | where OperationNameValue == "Microsoft.Storage/storageAccounts/write"
      | where ActivityStatusValue == "Success"
      | extend Properties = parse_json(Properties_d)
      | where Properties.requestbody has "allowBlobPublicAccess" 
        and Properties.requestbody has "true"
      | project TimeGenerated, Caller, CallerIpAddress, Resource, Properties
    queryFrequency: PT5M
    queryPeriod: PT1H
    triggerOperator: GreaterThan
    triggerThreshold: 0
    tactics:
      - DefenseEvasion
      - InitialAccess
    techniques:
      - T1562

  - name: Sensitive Data Pattern in Blob Name
    description: Detects blobs with names suggesting sensitive data
    severity: Medium
    enabled: true
    query: |
      StorageBlobLogs
      | where OperationName in ("PutBlob", "PutBlockList")
      | where Uri matches regex @"(?i)(password|secret|key|credential|ssn|credit.?card|pii|phi|pci)"
      | project TimeGenerated, AccountName, Uri, CallerIpAddress, AuthenticationType
    queryFrequency: PT1H
    queryPeriod: PT2H
    triggerOperator: GreaterThan
    triggerThreshold: 0
    tactics:
      - Collection
    techniques:
      - T1213
```

### Phase 4: Automated Response (Day 3)

#### Step 4.1: Auto-Disable Public Access Runbook

```powershell
# runbooks/Invoke-DisablePublicStorage.ps1

<#
.SYNOPSIS
    Emergency response runbook to disable public access on storage accounts.
    
.DESCRIPTION
    Triggered by Sentinel alert when public access is detected.
    Immediately disables public blob access and sends notification.
#>

param(
    [Parameter(Mandatory = $true)]
    [string]$ResourceId,
    
    [Parameter(Mandatory = $false)]
    [string]$AlertContext
)

$ErrorActionPreference = "Stop"
Connect-AzAccount -Identity

Write-Output "=== SECURITY INCIDENT RESPONSE ==="
Write-Output "Resource: $ResourceId"
Write-Output "Timestamp: $(Get-Date -Format 'o')"

# Parse resource ID
$parts = $ResourceId -split '/'
$subscriptionId = $parts[2]
$resourceGroupName = $parts[4]
$storageAccountName = $parts[8]

Set-AzContext -SubscriptionId $subscriptionId

# Phase 1: Immediate Containment
Write-Output ""
Write-Output "--- Phase 1: Immediate Containment ---"

# Get current storage account configuration
$storage = Get-AzStorageAccount -ResourceGroupName $resourceGroupName -Name $storageAccountName

Write-Output "Current public access setting: $($storage.AllowBlobPublicAccess)"

# Disable public access immediately
Write-Output "Disabling public blob access..."
Set-AzStorageAccount -ResourceGroupName $resourceGroupName `
    -Name $storageAccountName `
    -AllowBlobPublicAccess $false

Write-Output "Public access disabled."

# Also disable public network access
Write-Output "Disabling public network access..."
Set-AzStorageAccount -ResourceGroupName $resourceGroupName `
    -Name $storageAccountName `
    -PublicNetworkAccess Disabled

Write-Output "Public network access disabled."

# Phase 2: Evidence Collection
Write-Output ""
Write-Output "--- Phase 2: Evidence Collection ---"

# Get recent access logs
$context = $storage.Context
$logs = Get-AzStorageBlob -Container '$logs' -Context $context -MaxCount 100 | 
    Where-Object { $_.LastModified -gt (Get-Date).AddHours(-24) }

Write-Output "Found $($logs.Count) log entries from last 24 hours"

# Get activity logs
$startTime = (Get-Date).AddDays(-1)
$activityLogs = Get-AzActivityLog -ResourceId $ResourceId -StartTime $startTime

Write-Output "Activity log entries: $($activityLogs.Count)"

# Phase 3: Notification
Write-Output ""
Write-Output "--- Phase 3: Notification ---"

$incidentReport = @{
    incidentType = "SecurityBreach-PublicStorageAccess"
    resourceId = $ResourceId
    storageAccount = $storageAccountName
    detectedAt = (Get-Date -Format 'o')
    actionsTaken = @(
        "Disabled public blob access"
        "Disabled public network access"
        "Collected activity logs"
    )
    status = "Contained"
    requiresInvestigation = $true
}

Write-Output "Incident Report:"
$incidentReport | ConvertTo-Json

# Send to security team (webhook would be configured)
Write-Output ""
Write-Output "=== CONTAINMENT COMPLETE ==="
Write-Output "Next Steps:"
Write-Output "1. Security team to investigate access logs"
Write-Output "2. Identify what data was potentially accessed"
Write-Output "3. Determine if breach notification required"
Write-Output "4. Conduct root cause analysis"
```

### Phase 5: Compliance Monitoring (Day 3-4)

#### Step 5.1: Security Posture Dashboard

```kql
// kql/security-posture-storage.kql

// Storage Account Security Posture
Resources
| where type == "microsoft.storage/storageaccounts"
| extend 
    publicBlobAccess = properties.allowBlobPublicAccess,
    publicNetworkAccess = properties.publicNetworkAccess,
    httpsOnly = properties.supportsHttpsTrafficOnly,
    minTlsVersion = properties.minimumTlsVersion,
    sharedKeyAccess = properties.allowSharedKeyAccess
| extend securityScore = 
    (iff(publicBlobAccess == false, 25, 0) +
     iff(publicNetworkAccess == "Disabled", 25, 0) +
     iff(httpsOnly == true, 20, 0) +
     iff(minTlsVersion == "TLS1_2", 15, 0) +
     iff(sharedKeyAccess == false, 15, 0))
| extend securityStatus = case(
    securityScore == 100, "Fully Secure",
    securityScore >= 75, "Mostly Secure",
    securityScore >= 50, "Partially Secure",
    "At Risk"
  )
| project 
    name,
    resourceGroup,
    securityScore,
    securityStatus,
    publicBlobAccess,
    publicNetworkAccess,
    httpsOnly,
    minTlsVersion,
    sharedKeyAccess
| order by securityScore asc
```

---

## Validation & Testing

### Security Test Scenarios

1. **Policy Enforcement Test**
   ```bash
   # Attempt to create storage with public access
   az storage account create \
     --name testpublicstorage \
     --resource-group rg-test \
     --allow-blob-public-access true
   # Expected: Denied by policy
   ```

2. **Private Endpoint Test**
   - Verify storage only accessible from VNet
   - Attempt public access → should fail
   - Access via private endpoint → should succeed

3. **Threat Detection Test**
   - Simulate mass download
   - Verify Sentinel alert fires
   - Verify auto-response triggers

### Success Criteria

| Control | Test | Expected Result |
|---------|------|-----------------|
| Deny Public Access | Create storage with public access | Policy denies |
| Private Endpoints | Access from internet | Connection refused |
| Defender Alert | Upload malware test file | Alert generated |
| Auto-Response | Enable public access | Automatically disabled |

---

## Incident Response Playbook

```
┌─────────────────────────────────────────────────────────────────┐
│                  STORAGE BREACH RESPONSE                         │
├─────────────────────────────────────────────────────────────────┤
│                                                                  │
│  1. DETECTION (0-5 minutes)                                     │
│     └─▶ Sentinel alert fires                                    │
│     └─▶ Auto-response triggered                                 │
│     └─▶ SOC notified                                            │
│                                                                  │
│  2. CONTAINMENT (5-15 minutes)                                  │
│     └─▶ Disable public access (automated)                       │
│     └─▶ Revoke SAS tokens                                       │
│     └─▶ Block suspicious IPs                                    │
│                                                                  │
│  3. INVESTIGATION (15 min - 4 hours)                            │
│     └─▶ Review storage access logs                              │
│     └─▶ Identify accessed data                                  │
│     └─▶ Determine data sensitivity                              │
│     └─▶ Identify attacker TTPs                                  │
│                                                                  │
│  4. NOTIFICATION (As required)                                  │
│     └─▶ Legal/compliance assessment                             │
│     └─▶ Customer notification (if PII)                          │
│     └─▶ Regulatory notification (72h GDPR)                      │
│                                                                  │
│  5. REMEDIATION (1-7 days)                                      │
│     └─▶ Root cause analysis                                     │
│     └─▶ Policy enforcement review                               │
│     └─▶ Security control improvements                           │
│                                                                  │
│  6. POST-INCIDENT (1-2 weeks)                                   │
│     └─▶ Lessons learned documentation                           │
│     └─▶ Control effectiveness review                            │
│     └─▶ Training updates                                        │
│                                                                  │
└─────────────────────────────────────────────────────────────────┘
```
