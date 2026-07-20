using '../../main.bicep'

param primaryLocation = 'eastus'
param secondaryLocation = 'westus2'
param environment = 'prod'
param projectName = 'ops-platform'
param tags = {
  project: 'ops-platform'
  environment: 'prod'
  managedBy: 'bicep'
  costCenter: 'platform-engineering'
  organization: 'enterprise'
  repository: 'azure-ops-platform'
}
param enableZoneRedundancy = true
param enablePrivateEndpoints = true
param logRetentionDays = 365
param enableChaosEngineering = false
param enableAIOps = true
