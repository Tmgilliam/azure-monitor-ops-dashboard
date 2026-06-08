// =============================================================================
// diagnostic-settings.bicep
// Azure Monitor Operations Dashboard — Platform Diagnostic Settings
//
// Sends platform metrics and resource logs from an Azure resource to the
// Log Analytics workspace. Deploy per-resource or via Azure Policy at scale.
//
// Author: Dr. Tatianna Gilliam — Cloud & AI Architect
//
// Usage: Deploy to the resource group containing the target resource.
//   az deployment group create -g <rg> -f diagnostic-settings.bicep \
//     -p targetResourceName=<name> targetResourceType=<type> logAnalyticsWorkspaceId=<id>
// =============================================================================

targetScope = 'resourceGroup'

@description('Name of the existing Azure resource to configure diagnostics on.')
param targetResourceName string

@description('Resource type of the target. Example: Microsoft.Storage/storageAccounts')
param targetResourceType string = 'Microsoft.Storage/storageAccounts'

@description('Log Analytics workspace resource ID for log destination.')
param logAnalyticsWorkspaceId string

@description('Diagnostic setting name.')
param diagnosticSettingName string = 'diag-to-law-ops-prod'

@description('Enable all available log categories via categoryGroup.')
param enableAllLogs bool = true

@description('Specific log categories when enableAllLogs is false.')
param logCategories array = [
  'allLogs'
]

@description('Enable all platform metrics export.')
param enableMetrics bool = true

// Reference existing target resource using symbolic name derived from type
// For generic deployment, callers pass the correct resourceType and apiVersion.

resource targetResource 'Microsoft.Storage/storageAccounts@2023-01-01' existing = if (targetResourceType == 'Microsoft.Storage/storageAccounts') {
  name: targetResourceName
}

resource targetKeyVault 'Microsoft.KeyVault/vaults@2023-07-01' existing = if (targetResourceType == 'Microsoft.KeyVault/vaults') {
  name: targetResourceName
}

resource targetSql 'Microsoft.Sql/servers@2023-05-01-preview' existing = if (targetResourceType == 'Microsoft.Sql/servers') {
  name: targetResourceName
}

// Diagnostic settings are extension resources scoped to the target resource
resource storageDiag 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = if (targetResourceType == 'Microsoft.Storage/storageAccounts') {
  name: diagnosticSettingName
  scope: targetResource
  properties: {
    workspaceId: logAnalyticsWorkspaceId
    logs: enableAllLogs ? [
      {
        categoryGroup: 'allLogs'
        enabled: true
      }
    ] : [for category in logCategories: {
      category: category
      enabled: true
    }]
    metrics: enableMetrics ? [
      {
        category: 'AllMetrics'
        enabled: true
      }
    ] : []
  }
}

resource keyVaultDiag 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = if (targetResourceType == 'Microsoft.KeyVault/vaults') {
  name: diagnosticSettingName
  scope: targetKeyVault
  properties: {
    workspaceId: logAnalyticsWorkspaceId
    logs: enableAllLogs ? [
      {
        categoryGroup: 'allLogs'
        enabled: true
      }
    ] : [for category in logCategories: {
      category: category
      enabled: true
    }]
    metrics: enableMetrics ? [
      {
        category: 'AllMetrics'
        enabled: true
      }
    ] : []
  }
}

resource sqlDiag 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = if (targetResourceType == 'Microsoft.Sql/servers') {
  name: diagnosticSettingName
  scope: targetSql
  properties: {
    workspaceId: logAnalyticsWorkspaceId
    logs: enableAllLogs ? [
      {
        categoryGroup: 'allLogs'
        enabled: true
      }
    ] : [for category in logCategories: {
      category: category
      enabled: true
    }]
    metrics: enableMetrics ? [
      {
        category: 'AllMetrics'
        enabled: true
      }
    ] : []
  }
}

output diagnosticSettingName string = diagnosticSettingName
output targetResourceName string = targetResourceName
output targetResourceType string = targetResourceType
