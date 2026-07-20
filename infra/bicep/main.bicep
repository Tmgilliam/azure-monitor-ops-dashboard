// =============================================================================
// Azure Enterprise Operations Platform - Main Deployment
// =============================================================================
// Subscription-scope deployment for enterprise monitoring and operations
// Supports multi-region, hub-spoke topology with zero-trust networking
// =============================================================================

targetScope = 'subscription'

// -----------------------------------------------------------------------------
// Parameters
// -----------------------------------------------------------------------------

@description('Primary deployment region')
param primaryLocation string = 'eastus'

@description('Secondary deployment region for DR')
param secondaryLocation string = 'westus2'

@description('Environment name')
@allowed(['dev', 'staging', 'prod'])
param environment string

@description('Project name for resource naming')
param projectName string = 'ops-platform'

@description('Tags to apply to all resources')
param tags object = {
  project: projectName
  environment: environment
  managedBy: 'bicep'
  costCenter: 'platform-engineering'
}

@description('Enable zone redundancy for production workloads')
param enableZoneRedundancy bool = environment == 'prod'

@description('Enable private endpoints for all supported services')
param enablePrivateEndpoints bool = true

@description('Log Analytics workspace retention in days')
@minValue(30)
@maxValue(730)
param logRetentionDays int = environment == 'prod' ? 365 : 90

@description('Enable Azure Chaos Studio integration')
param enableChaosEngineering bool = environment != 'prod'

@description('Enable AIOps features (anomaly detection, predictive scaling)')
param enableAIOps bool = true

// -----------------------------------------------------------------------------
// Variables
// -----------------------------------------------------------------------------

var namingPrefix = '${projectName}-${environment}'
var resourceGroupNames = {
  monitoring: 'rg-${namingPrefix}-monitoring-${primaryLocation}'
  networking: 'rg-${namingPrefix}-networking-${primaryLocation}'
  security: 'rg-${namingPrefix}-security-${primaryLocation}'
  compute: 'rg-${namingPrefix}-compute-${primaryLocation}'
  identity: 'rg-${namingPrefix}-identity-${primaryLocation}'
  automation: 'rg-${namingPrefix}-automation-${primaryLocation}'
  dr: 'rg-${namingPrefix}-dr-${secondaryLocation}'
}

// -----------------------------------------------------------------------------
// Resource Groups
// -----------------------------------------------------------------------------

resource rgMonitoring 'Microsoft.Resources/resourceGroups@2024-03-01' = {
  name: resourceGroupNames.monitoring
  location: primaryLocation
  tags: union(tags, { purpose: 'monitoring' })
}

resource rgNetworking 'Microsoft.Resources/resourceGroups@2024-03-01' = {
  name: resourceGroupNames.networking
  location: primaryLocation
  tags: union(tags, { purpose: 'networking' })
}

resource rgSecurity 'Microsoft.Resources/resourceGroups@2024-03-01' = {
  name: resourceGroupNames.security
  location: primaryLocation
  tags: union(tags, { purpose: 'security' })
}

resource rgCompute 'Microsoft.Resources/resourceGroups@2024-03-01' = {
  name: resourceGroupNames.compute
  location: primaryLocation
  tags: union(tags, { purpose: 'compute' })
}

resource rgIdentity 'Microsoft.Resources/resourceGroups@2024-03-01' = {
  name: resourceGroupNames.identity
  location: primaryLocation
  tags: union(tags, { purpose: 'identity' })
}

resource rgAutomation 'Microsoft.Resources/resourceGroups@2024-03-01' = {
  name: resourceGroupNames.automation
  location: primaryLocation
  tags: union(tags, { purpose: 'automation' })
}

resource rgDR 'Microsoft.Resources/resourceGroups@2024-03-01' = {
  name: resourceGroupNames.dr
  location: secondaryLocation
  tags: union(tags, { purpose: 'disaster-recovery' })
}

// -----------------------------------------------------------------------------
// Module Deployments
// -----------------------------------------------------------------------------

// Networking - Hub-Spoke Topology with Azure Firewall
module networking 'modules/networking/hub-spoke.bicep' = {
  scope: rgNetworking
  name: 'deploy-networking-${uniqueString(deployment().name)}'
  params: {
    location: primaryLocation
    environment: environment
    namingPrefix: namingPrefix
    enableZoneRedundancy: enableZoneRedundancy
    enablePrivateEndpoints: enablePrivateEndpoints
    tags: tags
  }
}

// Identity - Managed Identities and RBAC
module identity 'modules/identity/managed-identities.bicep' = {
  scope: rgIdentity
  name: 'deploy-identity-${uniqueString(deployment().name)}'
  params: {
    location: primaryLocation
    environment: environment
    namingPrefix: namingPrefix
    tags: tags
  }
}

// Security - Key Vault, Defender, Private DNS
module security 'modules/security/security-baseline.bicep' = {
  scope: rgSecurity
  name: 'deploy-security-${uniqueString(deployment().name)}'
  params: {
    location: primaryLocation
    environment: environment
    namingPrefix: namingPrefix
    enablePrivateEndpoints: enablePrivateEndpoints
    vnetId: networking.outputs.hubVnetId
    subnetId: networking.outputs.privateEndpointSubnetId
    tags: tags
  }
  dependsOn: [networking]
}

// Monitoring - Log Analytics, Application Insights, DCR, Alerts
module monitoring 'modules/monitoring/observability-stack.bicep' = {
  scope: rgMonitoring
  name: 'deploy-monitoring-${uniqueString(deployment().name)}'
  params: {
    location: primaryLocation
    environment: environment
    namingPrefix: namingPrefix
    logRetentionDays: logRetentionDays
    enablePrivateEndpoints: enablePrivateEndpoints
    vnetId: networking.outputs.hubVnetId
    subnetId: networking.outputs.privateEndpointSubnetId
    keyVaultId: security.outputs.keyVaultId
    enableAIOps: enableAIOps
    tags: tags
  }
  dependsOn: [networking, security]
}

// Compute - Automation Account, Function Apps for auto-remediation
module compute 'modules/compute/automation-compute.bicep' = {
  scope: rgAutomation
  name: 'deploy-compute-${uniqueString(deployment().name)}'
  params: {
    location: primaryLocation
    environment: environment
    namingPrefix: namingPrefix
    logAnalyticsWorkspaceId: monitoring.outputs.logAnalyticsWorkspaceId
    appInsightsConnectionString: monitoring.outputs.appInsightsConnectionString
    keyVaultId: security.outputs.keyVaultId
    managedIdentityId: identity.outputs.automationIdentityId
    enableChaosEngineering: enableChaosEngineering
    tags: tags
  }
  dependsOn: [monitoring, security, identity]
}

// Governance - Azure Policy, Cost Management
module governance 'modules/governance/policy-compliance.bicep' = {
  scope: subscription()
  name: 'deploy-governance-${uniqueString(deployment().name)}'
  params: {
    environment: environment
    namingPrefix: namingPrefix
    logAnalyticsWorkspaceId: monitoring.outputs.logAnalyticsWorkspaceId
    tags: tags
  }
  dependsOn: [monitoring]
}

// DR - Secondary region resources
module disasterRecovery 'modules/monitoring/dr-monitoring.bicep' = if (environment == 'prod') {
  scope: rgDR
  name: 'deploy-dr-${uniqueString(deployment().name)}'
  params: {
    location: secondaryLocation
    environment: environment
    namingPrefix: namingPrefix
    primaryLogAnalyticsWorkspaceId: monitoring.outputs.logAnalyticsWorkspaceId
    tags: tags
  }
  dependsOn: [monitoring]
}

// -----------------------------------------------------------------------------
// Outputs
// -----------------------------------------------------------------------------

output resourceGroupIds object = {
  monitoring: rgMonitoring.id
  networking: rgNetworking.id
  security: rgSecurity.id
  compute: rgCompute.id
  identity: rgIdentity.id
  automation: rgAutomation.id
  dr: rgDR.id
}

output monitoringOutputs object = {
  logAnalyticsWorkspaceId: monitoring.outputs.logAnalyticsWorkspaceId
  appInsightsConnectionString: monitoring.outputs.appInsightsConnectionString
  dataCollectionEndpointId: monitoring.outputs.dataCollectionEndpointId
}

output networkingOutputs object = {
  hubVnetId: networking.outputs.hubVnetId
  firewallPrivateIp: networking.outputs.firewallPrivateIp
  bastionHostName: networking.outputs.bastionHostName
}

output securityOutputs object = {
  keyVaultId: security.outputs.keyVaultId
  keyVaultUri: security.outputs.keyVaultUri
}
