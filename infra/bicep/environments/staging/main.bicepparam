using '../../main.bicep'

param primaryLocation = 'eastus'
param secondaryLocation = 'westus2'
param environment = 'staging'
param projectName = 'ops-platform'
param tags = {
  project: 'ops-platform'
  environment: 'staging'
  managedBy: 'bicep'
  costCenter: 'platform-engineering'
  organization: 'enterprise'
  repository: 'azure-ops-platform'
}
param enableZoneRedundancy = false
param enablePrivateEndpoints = true
param logRetentionDays = 90
param enableChaosEngineering = true
param enableAIOps = true
