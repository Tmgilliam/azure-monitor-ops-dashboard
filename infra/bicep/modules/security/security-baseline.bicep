// =============================================================================
// Security Baseline Module
// =============================================================================
// Enterprise security with Key Vault, Defender for Cloud, Private Endpoints,
// and zero-trust architecture patterns
// =============================================================================

@description('Azure region for resources')
param location string

@description('Environment name')
param environment string

@description('Naming prefix for resources')
param namingPrefix string

@description('Enable private endpoints')
param enablePrivateEndpoints bool

@description('VNet ID for private endpoints')
param vnetId string

@description('Subnet ID for private endpoints')
param subnetId string

@description('Resource tags')
param tags object

// -----------------------------------------------------------------------------
// Variables
// -----------------------------------------------------------------------------

var keyVaultName = 'kv-${namingPrefix}-${uniqueString(resourceGroup().id)}'
var userAssignedIdentityName = 'id-${namingPrefix}-keyvault-${location}'

// -----------------------------------------------------------------------------
// User Assigned Managed Identity for Key Vault access
// -----------------------------------------------------------------------------

resource keyVaultIdentity 'Microsoft.ManagedIdentity/userAssignedIdentities@2023-01-31' = {
  name: userAssignedIdentityName
  location: location
  tags: tags
}

// -----------------------------------------------------------------------------
// Key Vault - Secrets Management
// -----------------------------------------------------------------------------

resource keyVault 'Microsoft.KeyVault/vaults@2023-07-01' = {
  name: keyVaultName
  location: location
  tags: tags
  properties: {
    sku: {
      family: 'A'
      name: environment == 'prod' ? 'premium' : 'standard'
    }
    tenantId: subscription().tenantId
    enabledForDeployment: true
    enabledForDiskEncryption: true
    enabledForTemplateDeployment: true
    enableRbacAuthorization: true
    enableSoftDelete: true
    softDeleteRetentionInDays: 90
    enablePurgeProtection: true
    publicNetworkAccess: enablePrivateEndpoints ? 'Disabled' : 'Enabled'
    networkAcls: {
      defaultAction: enablePrivateEndpoints ? 'Deny' : 'Allow'
      bypass: 'AzureServices'
      ipRules: []
      virtualNetworkRules: []
    }
  }
}

// Key Vault Diagnostic Settings
resource keyVaultDiagnostics 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = {
  name: 'diag-${keyVaultName}'
  scope: keyVault
  properties: {
    workspaceId: null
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
        category: 'AllMetrics'
        enabled: true
      }
    ]
  }
}

// Key Vault Private Endpoint
resource keyVaultPrivateEndpoint 'Microsoft.Network/privateEndpoints@2024-01-01' = if (enablePrivateEndpoints) {
  name: 'pe-${keyVaultName}'
  location: location
  tags: tags
  properties: {
    subnet: {
      id: subnetId
    }
    privateLinkServiceConnections: [
      {
        name: 'plsc-${keyVaultName}'
        properties: {
          privateLinkServiceId: keyVault.id
          groupIds: ['vault']
        }
      }
    ]
  }
}

// -----------------------------------------------------------------------------
// RBAC Role Assignments
// -----------------------------------------------------------------------------

// Key Vault Administrator role for the managed identity
resource keyVaultAdminRoleAssignment 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(keyVault.id, keyVaultIdentity.id, 'Key Vault Administrator')
  scope: keyVault
  properties: {
    principalId: keyVaultIdentity.properties.principalId
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', '00482a5a-887f-4fb3-b363-3b7fe8e74483')
    principalType: 'ServicePrincipal'
  }
}

// -----------------------------------------------------------------------------
// Defender for Cloud - Workload Protection
// -----------------------------------------------------------------------------

resource defenderForServers 'Microsoft.Security/pricings@2024-01-01' = if (environment == 'prod') {
  name: 'VirtualMachines'
  properties: {
    pricingTier: 'Standard'
    subPlan: 'P2'
    extensions: [
      {
        name: 'AgentlessVmScanning'
        isEnabled: 'True'
      }
      {
        name: 'MdeDesignatedSubscription'
        isEnabled: 'True'
      }
    ]
  }
}

resource defenderForStorage 'Microsoft.Security/pricings@2024-01-01' = if (environment == 'prod') {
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

resource defenderForKeyVaults 'Microsoft.Security/pricings@2024-01-01' = if (environment == 'prod') {
  name: 'KeyVaults'
  properties: {
    pricingTier: 'Standard'
  }
}

resource defenderForContainers 'Microsoft.Security/pricings@2024-01-01' = if (environment == 'prod') {
  name: 'Containers'
  properties: {
    pricingTier: 'Standard'
    extensions: [
      {
        name: 'ContainerRegistriesVulnerabilityAssessments'
        isEnabled: 'True'
      }
    ]
  }
}

// -----------------------------------------------------------------------------
// Security Contacts
// -----------------------------------------------------------------------------

resource securityContact 'Microsoft.Security/securityContacts@2023-12-01-preview' = if (environment == 'prod') {
  name: 'default'
  properties: {
    emails: 'security-team@example.com'
    phone: ''
    isEnabled: true
    notificationsSources: [
      {
        sourceType: 'Alert'
        minimalSeverity: 'Medium'
      }
      {
        sourceType: 'AttackPath'
        minimalRiskLevel: 'Critical'
      }
    ]
    notificationsByRole: {
      state: 'On'
      roles: ['Owner', 'Contributor', 'ServiceAdmin']
    }
  }
}

// -----------------------------------------------------------------------------
// Storage Account for Security Logs
// -----------------------------------------------------------------------------

var securityStorageName = 'st${replace(namingPrefix, '-', '')}sec${uniqueString(resourceGroup().id)}'

resource securityStorage 'Microsoft.Storage/storageAccounts@2023-05-01' = {
  name: take(securityStorageName, 24)
  location: location
  tags: tags
  kind: 'StorageV2'
  sku: {
    name: environment == 'prod' ? 'Standard_GRS' : 'Standard_LRS'
  }
  properties: {
    accessTier: 'Hot'
    allowBlobPublicAccess: false
    allowSharedKeyAccess: false
    defaultToOAuthAuthentication: true
    minimumTlsVersion: 'TLS1_2'
    supportsHttpsTrafficOnly: true
    publicNetworkAccess: enablePrivateEndpoints ? 'Disabled' : 'Enabled'
    networkAcls: {
      defaultAction: enablePrivateEndpoints ? 'Deny' : 'Allow'
      bypass: 'AzureServices'
    }
    encryption: {
      services: {
        blob: {
          enabled: true
          keyType: 'Account'
        }
        file: {
          enabled: true
          keyType: 'Account'
        }
        table: {
          enabled: true
          keyType: 'Account'
        }
        queue: {
          enabled: true
          keyType: 'Account'
        }
      }
      keySource: 'Microsoft.Storage'
      requireInfrastructureEncryption: true
    }
  }
}

// Immutable storage policy for compliance
resource securityBlobServices 'Microsoft.Storage/storageAccounts/blobServices@2023-05-01' = {
  parent: securityStorage
  name: 'default'
  properties: {
    deleteRetentionPolicy: {
      enabled: true
      days: 365
    }
    containerDeleteRetentionPolicy: {
      enabled: true
      days: 365
    }
    changeFeed: {
      enabled: true
      retentionInDays: 365
    }
    isVersioningEnabled: true
  }
}

resource securityLogsContainer 'Microsoft.Storage/storageAccounts/blobServices/containers@2023-05-01' = {
  parent: securityBlobServices
  name: 'security-logs'
  properties: {
    publicAccess: 'None'
    immutableStorageWithVersioning: {
      enabled: environment == 'prod'
    }
  }
}

// -----------------------------------------------------------------------------
// Outputs
// -----------------------------------------------------------------------------

output keyVaultId string = keyVault.id
output keyVaultUri string = keyVault.properties.vaultUri
output keyVaultName string = keyVault.name
output keyVaultIdentityId string = keyVaultIdentity.id
output keyVaultIdentityPrincipalId string = keyVaultIdentity.properties.principalId
output securityStorageId string = securityStorage.id
