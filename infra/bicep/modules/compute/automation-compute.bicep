// =============================================================================
// Automation & Compute Module
// =============================================================================
// Azure Automation, Function Apps for auto-remediation, and Chaos Studio
// =============================================================================

@description('Azure region for resources')
param location string

@description('Environment name')
param environment string

@description('Naming prefix for resources')
param namingPrefix string

@description('Log Analytics Workspace ID')
param logAnalyticsWorkspaceId string

@description('Application Insights connection string')
param appInsightsConnectionString string

@description('Key Vault resource ID')
param keyVaultId string

@description('Managed Identity ID for automation')
param managedIdentityId string

@description('Enable Chaos Engineering')
param enableChaosEngineering bool

@description('Resource tags')
param tags object

// -----------------------------------------------------------------------------
// Variables
// -----------------------------------------------------------------------------

var automationAccountName = 'aa-${namingPrefix}-${location}'
var functionAppName = 'func-${namingPrefix}-remediation-${location}'
var appServicePlanName = 'asp-${namingPrefix}-${location}'
var storageAccountName = 'st${replace(namingPrefix, '-', '')}func${uniqueString(resourceGroup().id)}'
var chaosTargetName = 'cht-${namingPrefix}-${location}'

// -----------------------------------------------------------------------------
// Storage Account for Function App
// -----------------------------------------------------------------------------

resource storageAccount 'Microsoft.Storage/storageAccounts@2023-05-01' = {
  name: take(storageAccountName, 24)
  location: location
  tags: tags
  kind: 'StorageV2'
  sku: {
    name: 'Standard_LRS'
  }
  properties: {
    accessTier: 'Hot'
    allowBlobPublicAccess: false
    allowSharedKeyAccess: true
    minimumTlsVersion: 'TLS1_2'
    supportsHttpsTrafficOnly: true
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
      }
      keySource: 'Microsoft.Storage'
    }
  }
}

// -----------------------------------------------------------------------------
// Azure Automation Account
// -----------------------------------------------------------------------------

resource automationAccount 'Microsoft.Automation/automationAccounts@2023-11-01' = {
  name: automationAccountName
  location: location
  tags: tags
  identity: {
    type: 'UserAssigned'
    userAssignedIdentities: {
      '${managedIdentityId}': {}
    }
  }
  properties: {
    sku: {
      name: 'Basic'
    }
    publicNetworkAccess: true
    disableLocalAuth: false
    encryption: {
      keySource: 'Microsoft.Automation'
    }
  }
}

// Link Automation Account to Log Analytics
resource automationDiagnostics 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = {
  name: 'diag-${automationAccountName}'
  scope: automationAccount
  properties: {
    workspaceId: logAnalyticsWorkspaceId
    logs: [
      {
        category: 'JobLogs'
        enabled: true
      }
      {
        category: 'JobStreams'
        enabled: true
      }
      {
        category: 'DscNodeStatus'
        enabled: true
      }
      {
        category: 'AuditEvent'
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

// PowerShell Modules for Runbooks
resource azAccountsModule 'Microsoft.Automation/automationAccounts/modules@2023-11-01' = {
  parent: automationAccount
  name: 'Az.Accounts'
  properties: {
    contentLink: {
      uri: 'https://www.powershellgallery.com/api/v2/package/Az.Accounts/2.13.1'
    }
  }
}

resource azComputeModule 'Microsoft.Automation/automationAccounts/modules@2023-11-01' = {
  parent: automationAccount
  name: 'Az.Compute'
  dependsOn: [azAccountsModule]
  properties: {
    contentLink: {
      uri: 'https://www.powershellgallery.com/api/v2/package/Az.Compute/7.1.0'
    }
  }
}

resource azMonitorModule 'Microsoft.Automation/automationAccounts/modules@2023-11-01' = {
  parent: automationAccount
  name: 'Az.Monitor'
  dependsOn: [azAccountsModule]
  properties: {
    contentLink: {
      uri: 'https://www.powershellgallery.com/api/v2/package/Az.Monitor/5.0.0'
    }
  }
}

// -----------------------------------------------------------------------------
// App Service Plan for Function Apps
// -----------------------------------------------------------------------------

resource appServicePlan 'Microsoft.Web/serverfarms@2023-12-01' = {
  name: appServicePlanName
  location: location
  tags: tags
  kind: 'functionapp'
  sku: {
    name: environment == 'prod' ? 'EP1' : 'Y1'
    tier: environment == 'prod' ? 'ElasticPremium' : 'Dynamic'
  }
  properties: {
    maximumElasticWorkerCount: environment == 'prod' ? 20 : 1
    reserved: true
    zoneRedundant: environment == 'prod'
  }
}

// -----------------------------------------------------------------------------
// Function App - Alert Processing & Auto-Remediation
// -----------------------------------------------------------------------------

resource functionApp 'Microsoft.Web/sites@2023-12-01' = {
  name: functionAppName
  location: location
  tags: union(tags, { 'azd-service-name': 'remediation-functions' })
  kind: 'functionapp,linux'
  identity: {
    type: 'UserAssigned'
    userAssignedIdentities: {
      '${managedIdentityId}': {}
    }
  }
  properties: {
    serverFarmId: appServicePlan.id
    httpsOnly: true
    publicNetworkAccess: 'Enabled'
    siteConfig: {
      linuxFxVersion: 'PYTHON|3.11'
      pythonVersion: '3.11'
      ftpsState: 'Disabled'
      minTlsVersion: '1.2'
      http20Enabled: true
      functionAppScaleLimit: environment == 'prod' ? 100 : 10
      minimumElasticInstanceCount: environment == 'prod' ? 1 : 0
      appSettings: [
        {
          name: 'AzureWebJobsStorage'
          value: 'DefaultEndpointsProtocol=https;AccountName=${storageAccount.name};EndpointSuffix=${az.environment().suffixes.storage};AccountKey=${storageAccount.listKeys().keys[0].value}'
        }
        {
          name: 'FUNCTIONS_EXTENSION_VERSION'
          value: '~4'
        }
        {
          name: 'FUNCTIONS_WORKER_RUNTIME'
          value: 'python'
        }
        {
          name: 'APPLICATIONINSIGHTS_CONNECTION_STRING'
          value: appInsightsConnectionString
        }
        {
          name: 'AZURE_CLIENT_ID'
          value: reference(managedIdentityId, '2023-01-31').clientId
        }
        {
          name: 'KEY_VAULT_URL'
          value: reference(keyVaultId, '2023-07-01').vaultUri
        }
        {
          name: 'AUTOMATION_ACCOUNT_NAME'
          value: automationAccountName
        }
        {
          name: 'ENVIRONMENT'
          value: environment
        }
        {
          name: 'SCM_DO_BUILD_DURING_DEPLOYMENT'
          value: 'true'
        }
      ]
    }
  }
}

// Function App Diagnostic Settings
resource functionDiagnostics 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = {
  name: 'diag-${functionAppName}'
  scope: functionApp
  properties: {
    workspaceId: logAnalyticsWorkspaceId
    logs: [
      {
        category: 'FunctionAppLogs'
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

// -----------------------------------------------------------------------------
// Azure Chaos Studio (for non-prod environments)
// -----------------------------------------------------------------------------

resource chaosTarget 'Microsoft.Chaos/targets@2024-01-01' = if (enableChaosEngineering) {
  name: chaosTargetName
  location: location
  properties: {}
}

resource chaosExperiment 'Microsoft.Chaos/experiments@2024-01-01' = if (enableChaosEngineering) {
  name: 'exp-${namingPrefix}-vm-shutdown'
  location: location
  tags: union(tags, { purpose: 'chaos-engineering' })
  identity: {
    type: 'UserAssigned'
    userAssignedIdentities: {
      '${managedIdentityId}': {}
    }
  }
  properties: {
    selectors: [
      {
        type: 'List'
        id: 'selector1'
        targets: []
      }
    ]
    steps: [
      {
        name: 'VM Shutdown Step'
        branches: [
          {
            name: 'VM Shutdown Branch'
            actions: [
              {
                type: 'continuous'
                name: 'urn:csci:microsoft:virtualMachine:shutdown/1.0'
                selectorId: 'selector1'
                duration: 'PT5M'
                parameters: [
                  {
                    key: 'abruptShutdown'
                    value: 'false'
                  }
                ]
              }
            ]
          }
        ]
      }
    ]
  }
}

// -----------------------------------------------------------------------------
// Outputs
// -----------------------------------------------------------------------------

output automationAccountId string = automationAccount.id
output automationAccountName string = automationAccount.name
output functionAppId string = functionApp.id
output functionAppName string = functionApp.name
output functionAppHostname string = functionApp.properties.defaultHostName
output storageAccountId string = storageAccount.id
output chaosExperimentId string = enableChaosEngineering ? chaosExperiment.id : ''
