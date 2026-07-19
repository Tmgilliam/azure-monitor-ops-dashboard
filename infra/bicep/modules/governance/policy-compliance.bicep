// =============================================================================
// Governance & Policy Module
// =============================================================================
// Azure Policy, Cost Management, and compliance enforcement
// Subscription-scope deployment for policy assignments
// =============================================================================

targetScope = 'subscription'

@description('Environment name')
param environment string

@description('Naming prefix for resources')
param namingPrefix string

@description('Log Analytics Workspace ID for diagnostics')
param logAnalyticsWorkspaceId string

@description('Resource tags')
param tags object

// -----------------------------------------------------------------------------
// Variables
// -----------------------------------------------------------------------------

var policyAssignmentPrefix = 'pa-${namingPrefix}'

// Built-in policy definition IDs
var builtInPolicies = {
  requireTagsOnResources: '/providers/Microsoft.Authorization/policyDefinitions/1e30110a-5ceb-460c-a204-c1c3969c6d62'
  allowedLocations: '/providers/Microsoft.Authorization/policyDefinitions/e56962a6-4747-49cd-b67b-bf8b01975c4c'
  auditVMsWithoutManagedDisks: '/providers/Microsoft.Authorization/policyDefinitions/06a78e20-9358-41c9-923c-fb736d382a4d'
  deployDiagnosticSettings: '/providers/Microsoft.Authorization/policyDefinitions/b7c71e3e-24e3-44c8-b6ad-d7c0dfdb6a6b'
  auditStorageEncryption: '/providers/Microsoft.Authorization/policyDefinitions/0f550f74-7c8f-4f73-9936-ad9c8a4bb2d8'
  enforceHttpsStorage: '/providers/Microsoft.Authorization/policyDefinitions/404c3081-a854-4457-ae30-26a93ef643f9'
  auditSecureTransfer: '/providers/Microsoft.Authorization/policyDefinitions/404c3081-a854-4457-ae30-26a93ef643f9'
  auditAzureDefender: '/providers/Microsoft.Authorization/policyDefinitions/1f3afdf9-d0c9-4c3d-847f-89da613e70a8'
  requireNsgOnSubnets: '/providers/Microsoft.Authorization/policyDefinitions/b7a1d64d-bfc9-4d51-ae0a-d8aa4ab95a93'
  denyPublicIp: '/providers/Microsoft.Authorization/policyDefinitions/83a86a26-fd1f-447c-b59d-e51f44264114'
}

// Allowed Azure regions
var allowedRegions = [
  'eastus'
  'eastus2'
  'westus'
  'westus2'
  'centralus'
  'northcentralus'
  'southcentralus'
]

// Required tags
var requiredTags = [
  'environment'
  'project'
  'costCenter'
  'managedBy'
]

// -----------------------------------------------------------------------------
// Custom Policy Definition - Require Azure Monitor Agent
// -----------------------------------------------------------------------------

resource requireAmaPolicy 'Microsoft.Authorization/policyDefinitions@2023-04-01' = {
  name: 'require-azure-monitor-agent'
  properties: {
    displayName: 'Require Azure Monitor Agent on Virtual Machines'
    description: 'Audit VMs without Azure Monitor Agent extension installed'
    policyType: 'Custom'
    mode: 'Indexed'
    metadata: {
      version: '1.0.0'
      category: 'Monitoring'
    }
    parameters: {}
    policyRule: {
      if: {
        allOf: [
          {
            field: 'type'
            equals: 'Microsoft.Compute/virtualMachines'
          }
          {
            field: 'Microsoft.Compute/virtualMachines/extensions[*].type'
            notContains: 'AzureMonitorLinuxAgent'
          }
          {
            field: 'Microsoft.Compute/virtualMachines/extensions[*].type'
            notContains: 'AzureMonitorWindowsAgent'
          }
        ]
      }
      then: {
        effect: 'audit'
      }
    }
  }
}

// -----------------------------------------------------------------------------
// Custom Policy Definition - Require Data Collection Rule Association
// -----------------------------------------------------------------------------

resource requireDcrPolicy 'Microsoft.Authorization/policyDefinitions@2023-04-01' = {
  name: 'require-dcr-association'
  properties: {
    displayName: 'Require Data Collection Rule Association on VMs'
    description: 'Ensure all VMs have a Data Collection Rule association for monitoring'
    policyType: 'Custom'
    mode: 'Indexed'
    metadata: {
      version: '1.0.0'
      category: 'Monitoring'
    }
    parameters: {
      effect: {
        type: 'String'
        metadata: {
          displayName: 'Effect'
          description: 'Enable or disable the execution of the policy'
        }
        allowedValues: ['Audit', 'Deny', 'Disabled']
        defaultValue: 'Audit'
      }
    }
    policyRule: {
      if: {
        allOf: [
          {
            field: 'type'
            equals: 'Microsoft.Compute/virtualMachines'
          }
        ]
      }
      then: {
        effect: '[parameters(\'effect\')]'
        details: {
          type: 'Microsoft.Insights/dataCollectionRuleAssociations'
          existenceCondition: {
            field: 'Microsoft.Insights/dataCollectionRuleAssociations/dataCollectionRuleId'
            exists: 'true'
          }
        }
      }
    }
  }
}

// -----------------------------------------------------------------------------
// Policy Initiative - Enterprise Monitoring Standards
// -----------------------------------------------------------------------------

resource monitoringInitiative 'Microsoft.Authorization/policySetDefinitions@2023-04-01' = {
  name: 'initiative-monitoring-standards'
  properties: {
    displayName: 'Enterprise Monitoring Standards'
    description: 'Policy set ensuring all resources meet monitoring requirements'
    policyType: 'Custom'
    metadata: {
      version: '1.0.0'
      category: 'Monitoring'
    }
    parameters: {}
    policyDefinitions: [
      {
        policyDefinitionId: requireAmaPolicy.id
        policyDefinitionReferenceId: 'RequireAzureMonitorAgent'
        parameters: {}
      }
      {
        policyDefinitionId: requireDcrPolicy.id
        policyDefinitionReferenceId: 'RequireDcrAssociation'
        parameters: {
          effect: {
            value: environment == 'prod' ? 'Audit' : 'Disabled'
          }
        }
      }
    ]
  }
}

// -----------------------------------------------------------------------------
// Policy Assignments
// -----------------------------------------------------------------------------

// Monitoring Initiative Assignment
resource monitoringInitiativeAssignment 'Microsoft.Authorization/policyAssignments@2023-04-01' = {
  name: '${policyAssignmentPrefix}-monitoring'
  location: 'eastus'
  identity: {
    type: 'SystemAssigned'
  }
  properties: {
    displayName: 'Enterprise Monitoring Standards'
    description: 'Ensure all resources meet monitoring requirements'
    policyDefinitionId: monitoringInitiative.id
    enforcementMode: 'Default'
    parameters: {}
    nonComplianceMessages: [
      {
        message: 'This resource does not meet enterprise monitoring standards. Ensure Azure Monitor Agent is installed and a Data Collection Rule is associated.'
      }
    ]
  }
}

// Allowed Locations Assignment
resource allowedLocationsAssignment 'Microsoft.Authorization/policyAssignments@2023-04-01' = {
  name: '${policyAssignmentPrefix}-allowed-locations'
  properties: {
    displayName: 'Allowed Azure Regions'
    description: 'Restrict resource deployment to approved regions'
    policyDefinitionId: builtInPolicies.allowedLocations
    enforcementMode: environment == 'prod' ? 'Default' : 'DoNotEnforce'
    parameters: {
      listOfAllowedLocations: {
        value: allowedRegions
      }
    }
    nonComplianceMessages: [
      {
        message: 'Resources must be deployed to approved Azure regions: ${join(allowedRegions, ', ')}'
      }
    ]
  }
}

// Require Tags Assignment
resource requireTagsAssignment 'Microsoft.Authorization/policyAssignments@2023-04-01' = [for tag in requiredTags: {
  name: '${policyAssignmentPrefix}-tag-${tag}'
  properties: {
    displayName: 'Require ${tag} tag on resources'
    description: 'Audit resources missing the ${tag} tag'
    policyDefinitionId: builtInPolicies.requireTagsOnResources
    enforcementMode: 'Default'
    parameters: {
      tagName: {
        value: tag
      }
    }
    nonComplianceMessages: [
      {
        message: 'Resource is missing required tag: ${tag}'
      }
    ]
  }
}]

// Storage Security Assignment
resource storageSecurityAssignment 'Microsoft.Authorization/policyAssignments@2023-04-01' = {
  name: '${policyAssignmentPrefix}-storage-https'
  properties: {
    displayName: 'Enforce HTTPS for Storage Accounts'
    description: 'Storage accounts must require HTTPS traffic'
    policyDefinitionId: builtInPolicies.enforceHttpsStorage
    enforcementMode: 'Default'
    nonComplianceMessages: [
      {
        message: 'Storage accounts must be configured to require HTTPS traffic only'
      }
    ]
  }
}

// VM Managed Disks Assignment
resource vmManagedDisksAssignment 'Microsoft.Authorization/policyAssignments@2023-04-01' = {
  name: '${policyAssignmentPrefix}-vm-managed-disks'
  properties: {
    displayName: 'Audit VMs without Managed Disks'
    description: 'Audit virtual machines that do not use managed disks'
    policyDefinitionId: builtInPolicies.auditVMsWithoutManagedDisks
    enforcementMode: 'Default'
    nonComplianceMessages: [
      {
        message: 'Virtual machines should use managed disks for improved reliability and security'
      }
    ]
  }
}

// Deny Public IP (Production only)
resource denyPublicIpAssignment 'Microsoft.Authorization/policyAssignments@2023-04-01' = if (environment == 'prod') {
  name: '${policyAssignmentPrefix}-deny-public-ip'
  properties: {
    displayName: 'Deny Public IP Addresses'
    description: 'Prevent creation of public IP addresses in production'
    policyDefinitionId: builtInPolicies.denyPublicIp
    enforcementMode: 'Default'
    nonComplianceMessages: [
      {
        message: 'Public IP addresses are not allowed in production. Use private endpoints or Azure Bastion for connectivity.'
      }
    ]
  }
}

// -----------------------------------------------------------------------------
// Budget - Cost Management
// -----------------------------------------------------------------------------

resource monthlyBudget 'Microsoft.Consumption/budgets@2023-11-01' = {
  name: 'budget-${namingPrefix}-monthly'
  properties: {
    category: 'Cost'
    amount: environment == 'prod' ? 50000 : 5000
    timeGrain: 'Monthly'
    timePeriod: {
      startDate: '${utcNow('yyyy-MM')}-01'
    }
    filter: {
      tags: {
        values: [namingPrefix]
        name: 'project'
        operator: 'In'
      }
    }
    notifications: {
      actual_80_Percent: {
        enabled: true
        operator: 'GreaterThan'
        threshold: 80
        thresholdType: 'Actual'
        contactEmails: ['ops-alerts@example.com', 'finops@example.com']
        contactRoles: ['Owner', 'Contributor']
      }
      actual_100_Percent: {
        enabled: true
        operator: 'GreaterThan'
        threshold: 100
        thresholdType: 'Actual'
        contactEmails: ['ops-alerts@example.com', 'finops@example.com', 'management@example.com']
        contactRoles: ['Owner']
      }
      forecasted_110_Percent: {
        enabled: true
        operator: 'GreaterThan'
        threshold: 110
        thresholdType: 'Forecasted'
        contactEmails: ['ops-alerts@example.com', 'finops@example.com']
        contactRoles: ['Owner', 'Contributor']
      }
    }
  }
}

// -----------------------------------------------------------------------------
// Outputs
// -----------------------------------------------------------------------------

output monitoringInitiativeId string = monitoringInitiative.id
output monitoringAssignmentId string = monitoringInitiativeAssignment.id
output budgetId string = monthlyBudget.id
output policyDefinitions object = {
  requireAma: requireAmaPolicy.id
  requireDcr: requireDcrPolicy.id
}
