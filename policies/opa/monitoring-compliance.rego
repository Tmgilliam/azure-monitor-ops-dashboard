# Open Policy Agent (OPA) Policies for Azure Operations Platform
# Validates Bicep/ARM templates for monitoring compliance

package azure.monitoring

import future.keywords.if
import future.keywords.in

# Deny resources without required tags
deny[msg] if {
    resource := input.resources[_]
    required_tags := {"environment", "project", "costCenter", "managedBy"}
    missing := required_tags - object.keys(resource.tags)
    count(missing) > 0
    msg := sprintf("Resource '%s' is missing required tags: %v", [resource.name, missing])
}

# Deny VMs without Azure Monitor Agent extension
deny[msg] if {
    resource := input.resources[_]
    resource.type == "Microsoft.Compute/virtualMachines"
    not has_monitor_agent(resource)
    msg := sprintf("VM '%s' must have Azure Monitor Agent extension configured", [resource.name])
}

has_monitor_agent(vm) if {
    extension := input.resources[_]
    extension.type == "Microsoft.Compute/virtualMachines/extensions"
    extension.properties.type in ["AzureMonitorLinuxAgent", "AzureMonitorWindowsAgent"]
    startswith(extension.name, vm.name)
}

# Deny Log Analytics workspaces with insufficient retention
deny[msg] if {
    resource := input.resources[_]
    resource.type == "Microsoft.OperationalInsights/workspaces"
    resource.properties.retentionInDays < 90
    msg := sprintf("Log Analytics workspace '%s' must have at least 90 days retention, got %d", 
        [resource.name, resource.properties.retentionInDays])
}

# Deny workspaces without proper SKU for production
deny[msg] if {
    resource := input.resources[_]
    resource.type == "Microsoft.OperationalInsights/workspaces"
    resource.tags.environment == "prod"
    resource.properties.sku.name != "PerGB2018"
    msg := sprintf("Production workspace '%s' must use PerGB2018 SKU", [resource.name])
}

# Warn if diagnostic settings are not configured
warn[msg] if {
    resource := input.resources[_]
    resource.type in [
        "Microsoft.KeyVault/vaults",
        "Microsoft.Storage/storageAccounts",
        "Microsoft.Compute/virtualMachines",
        "Microsoft.Network/azureFirewalls"
    ]
    not has_diagnostic_settings(resource)
    msg := sprintf("Resource '%s' should have diagnostic settings configured", [resource.name])
}

has_diagnostic_settings(res) if {
    diag := input.resources[_]
    diag.type == "Microsoft.Insights/diagnosticSettings"
    diag.scope == res.id
}

# Deny action groups without email receivers for production
deny[msg] if {
    resource := input.resources[_]
    resource.type == "Microsoft.Insights/actionGroups"
    input.parameters.environment == "prod"
    count(resource.properties.emailReceivers) == 0
    msg := sprintf("Production action group '%s' must have email receivers configured", [resource.name])
}

# Deny scheduled query rules without action groups
deny[msg] if {
    resource := input.resources[_]
    resource.type == "Microsoft.Insights/scheduledQueryRules"
    resource.properties.enabled == true
    count(resource.properties.actions.actionGroups) == 0
    msg := sprintf("Alert rule '%s' must have action groups configured", [resource.name])
}

# Deny Data Collection Rules without valid destinations
deny[msg] if {
    resource := input.resources[_]
    resource.type == "Microsoft.Insights/dataCollectionRules"
    count(resource.properties.destinations.logAnalytics) == 0
    msg := sprintf("DCR '%s' must have Log Analytics destination configured", [resource.name])
}

# Warn on DCRs without performance counters for VMs
warn[msg] if {
    resource := input.resources[_]
    resource.type == "Microsoft.Insights/dataCollectionRules"
    resource.tags.purpose == "vm-performance"
    not resource.properties.dataSources.performanceCounters
    msg := sprintf("VM DCR '%s' should have performance counters configured", [resource.name])
}

# Deny resources in non-approved regions
deny[msg] if {
    resource := input.resources[_]
    approved_regions := {"eastus", "eastus2", "westus", "westus2", "centralus"}
    not resource.location in approved_regions
    resource.location != "global"
    msg := sprintf("Resource '%s' is deployed in non-approved region '%s'", 
        [resource.name, resource.location])
}

# Deny Key Vault without purge protection
deny[msg] if {
    resource := input.resources[_]
    resource.type == "Microsoft.KeyVault/vaults"
    resource.properties.enablePurgeProtection != true
    msg := sprintf("Key Vault '%s' must have purge protection enabled", [resource.name])
}

# Deny storage accounts with public blob access
deny[msg] if {
    resource := input.resources[_]
    resource.type == "Microsoft.Storage/storageAccounts"
    resource.properties.allowBlobPublicAccess == true
    msg := sprintf("Storage account '%s' must not allow public blob access", [resource.name])
}

# Cost optimization - warn on premium SKUs in non-prod
warn[msg] if {
    resource := input.resources[_]
    input.parameters.environment != "prod"
    resource.type == "Microsoft.KeyVault/vaults"
    resource.properties.sku.name == "premium"
    msg := sprintf("Non-production Key Vault '%s' uses premium SKU - consider standard for cost savings", 
        [resource.name])
}

# Compliance summary
compliance_score = score if {
    total_rules := count(deny) + count(warn)
    passing_rules := total_rules - count(deny)
    score := (passing_rules / total_rules) * 100
}
