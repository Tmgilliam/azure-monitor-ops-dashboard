using '../../main.bicep'

param primaryLocation = 'eastus'
param secondaryLocation = 'westus2'
param environment = 'dev'
param projectName = 'ops-platform'
param tags = {
  project: 'ops-platform'
  environment: 'dev'
  managedBy: 'bicep'
  costCenter: 'platform-engineering'
  organization: 'enterprise'
  repository: 'azure-ops-platform'
}
param enableZoneRedundancy = false
param enablePrivateEndpoints = false
param logRetentionDays = 30
param enableChaosEngineering = true
param enableAIOps = true
