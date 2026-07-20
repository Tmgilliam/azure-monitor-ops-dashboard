// =============================================================================
// Managed Identities Module
// =============================================================================
// User-assigned managed identities for workload identity federation
// and zero-trust access patterns
// =============================================================================

@description('Azure region for resources')
param location string

@description('Environment name')
param environment string

@description('Naming prefix for resources')
param namingPrefix string

@description('Resource tags')
param tags object

// -----------------------------------------------------------------------------
// Managed Identities
// -----------------------------------------------------------------------------

// Automation Identity - For runbooks and auto-remediation
resource automationIdentity 'Microsoft.ManagedIdentity/userAssignedIdentities@2023-01-31' = {
  name: 'id-${namingPrefix}-automation-${location}'
  location: location
  tags: union(tags, { purpose: 'automation' })
}

// Monitoring Identity - For data collection and alerting
resource monitoringIdentity 'Microsoft.ManagedIdentity/userAssignedIdentities@2023-01-31' = {
  name: 'id-${namingPrefix}-monitoring-${location}'
  location: location
  tags: union(tags, { purpose: 'monitoring' })
}

// Function App Identity - For alert processing functions
resource functionIdentity 'Microsoft.ManagedIdentity/userAssignedIdentities@2023-01-31' = {
  name: 'id-${namingPrefix}-functions-${location}'
  location: location
  tags: union(tags, { purpose: 'functions' })
}

// AKS Identity - For Kubernetes workloads
resource aksIdentity 'Microsoft.ManagedIdentity/userAssignedIdentities@2023-01-31' = {
  name: 'id-${namingPrefix}-aks-${location}'
  location: location
  tags: union(tags, { purpose: 'kubernetes' })
}

// Deployment Identity - For CI/CD pipelines
resource deploymentIdentity 'Microsoft.ManagedIdentity/userAssignedIdentities@2023-01-31' = {
  name: 'id-${namingPrefix}-deployment-${location}'
  location: location
  tags: union(tags, { purpose: 'deployment' })
}

// -----------------------------------------------------------------------------
// Federated Credentials for GitHub Actions
// -----------------------------------------------------------------------------

resource githubFederatedCredential 'Microsoft.ManagedIdentity/userAssignedIdentities/federatedIdentityCredentials@2023-01-31' = {
  parent: deploymentIdentity
  name: 'github-actions-main'
  properties: {
    issuer: 'https://token.actions.githubusercontent.com'
    subject: 'repo:${tags.?organization ?? 'org'}/${tags.?repository ?? 'repo'}:ref:refs/heads/main'
    audiences: ['api://AzureADTokenExchange']
  }
}

resource githubFederatedCredentialPR 'Microsoft.ManagedIdentity/userAssignedIdentities/federatedIdentityCredentials@2023-01-31' = {
  parent: deploymentIdentity
  name: 'github-actions-pr'
  properties: {
    issuer: 'https://token.actions.githubusercontent.com'
    subject: 'repo:${tags.?organization ?? 'org'}/${tags.?repository ?? 'repo'}:pull_request'
    audiences: ['api://AzureADTokenExchange']
  }
}

// -----------------------------------------------------------------------------
// RBAC Role Assignments at Subscription Level
// -----------------------------------------------------------------------------

// Monitoring Contributor for monitoring identity
resource monitoringContributorRole 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(subscription().id, monitoringIdentity.id, 'Monitoring Contributor')
  properties: {
    principalId: monitoringIdentity.properties.principalId
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', '749f88d5-cbae-40b8-bcfc-e573ddc772fa')
    principalType: 'ServicePrincipal'
    description: 'Monitoring Contributor for observability platform'
  }
}

// Log Analytics Contributor for monitoring identity
resource logAnalyticsContributorRole 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(subscription().id, monitoringIdentity.id, 'Log Analytics Contributor')
  properties: {
    principalId: monitoringIdentity.properties.principalId
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', '92aaf0da-9dab-42b6-94a3-d43ce8d16293')
    principalType: 'ServicePrincipal'
    description: 'Log Analytics Contributor for workspace management'
  }
}

// Virtual Machine Contributor for automation identity
resource vmContributorRole 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(subscription().id, automationIdentity.id, 'Virtual Machine Contributor')
  properties: {
    principalId: automationIdentity.properties.principalId
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', '9980e02c-c2be-4d73-94e8-173b1dc7cf3c')
    principalType: 'ServicePrincipal'
    description: 'VM Contributor for auto-remediation runbooks'
  }
}

// Reader for function identity (read telemetry data)
resource readerRole 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(subscription().id, functionIdentity.id, 'Reader')
  properties: {
    principalId: functionIdentity.properties.principalId
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', 'acdd72a7-3385-48ef-bd42-f606fba81ae7')
    principalType: 'ServicePrincipal'
    description: 'Reader for alert processing functions'
  }
}

// Contributor for deployment identity
resource deploymentContributorRole 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(subscription().id, deploymentIdentity.id, 'Contributor')
  properties: {
    principalId: deploymentIdentity.properties.principalId
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', 'b24988ac-6180-42a0-ab88-20f7382dd24c')
    principalType: 'ServicePrincipal'
    description: 'Contributor for CI/CD deployments'
  }
}

// -----------------------------------------------------------------------------
// Outputs
// -----------------------------------------------------------------------------

output automationIdentityId string = automationIdentity.id
output automationIdentityPrincipalId string = automationIdentity.properties.principalId
output automationIdentityClientId string = automationIdentity.properties.clientId

output monitoringIdentityId string = monitoringIdentity.id
output monitoringIdentityPrincipalId string = monitoringIdentity.properties.principalId
output monitoringIdentityClientId string = monitoringIdentity.properties.clientId

output functionIdentityId string = functionIdentity.id
output functionIdentityPrincipalId string = functionIdentity.properties.principalId
output functionIdentityClientId string = functionIdentity.properties.clientId

output aksIdentityId string = aksIdentity.id
output aksIdentityPrincipalId string = aksIdentity.properties.principalId
output aksIdentityClientId string = aksIdentity.properties.clientId

output deploymentIdentityId string = deploymentIdentity.id
output deploymentIdentityPrincipalId string = deploymentIdentity.properties.principalId
output deploymentIdentityClientId string = deploymentIdentity.properties.clientId
