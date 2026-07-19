// =============================================================================
// FinOps Budget Alerts Module
// =============================================================================
// Cost management and optimization alerting
// =============================================================================

targetScope = 'subscription'

@description('Budget name prefix')
param budgetPrefix string = 'budget-ops-platform'

@description('Monthly budget amount in USD')
param monthlyBudgetAmount int = 50000

@description('Alert thresholds as percentages')
param alertThresholds array = [50, 75, 90, 100, 110]

@description('Contact emails for budget alerts')
param contactEmails array = ['finops@example.com', 'ops-alerts@example.com']

@description('Environment')
param environment string

@description('Tags')
param tags object = {}

// Resource group level budgets
var resourceGroupBudgets = [
  {
    name: 'monitoring'
    amount: environment == 'prod' ? 15000 : 1500
    filter: {
      resourceGroups: ['rg-ops-platform-${environment}-monitoring-*']
    }
  }
  {
    name: 'networking'
    amount: environment == 'prod' ? 10000 : 1000
    filter: {
      resourceGroups: ['rg-ops-platform-${environment}-networking-*']
    }
  }
  {
    name: 'compute'
    amount: environment == 'prod' ? 20000 : 2000
    filter: {
      resourceGroups: ['rg-ops-platform-${environment}-compute-*', 'rg-ops-platform-${environment}-automation-*']
    }
  }
]

// Main subscription budget
resource subscriptionBudget 'Microsoft.Consumption/budgets@2023-11-01' = {
  name: '${budgetPrefix}-${environment}-monthly'
  properties: {
    category: 'Cost'
    amount: monthlyBudgetAmount
    timeGrain: 'Monthly'
    timePeriod: {
      startDate: '${utcNow('yyyy-MM')}-01'
    }
    filter: {
      tags: {
        values: [environment]
        name: 'environment'
        operator: 'In'
      }
    }
    notifications: {
      actual_50_percent: {
        enabled: true
        operator: 'GreaterThan'
        threshold: 50
        thresholdType: 'Actual'
        contactEmails: contactEmails
        contactRoles: ['Contributor']
      }
      actual_75_percent: {
        enabled: true
        operator: 'GreaterThan'
        threshold: 75
        thresholdType: 'Actual'
        contactEmails: contactEmails
        contactRoles: ['Contributor', 'Owner']
      }
      actual_90_percent: {
        enabled: true
        operator: 'GreaterThan'
        threshold: 90
        thresholdType: 'Actual'
        contactEmails: contactEmails
        contactRoles: ['Owner']
      }
      actual_100_percent: {
        enabled: true
        operator: 'GreaterThan'
        threshold: 100
        thresholdType: 'Actual'
        contactEmails: contactEmails
        contactRoles: ['Owner']
      }
      forecasted_110_percent: {
        enabled: true
        operator: 'GreaterThan'
        threshold: 110
        thresholdType: 'Forecasted'
        contactEmails: contactEmails
        contactRoles: ['Owner']
      }
    }
  }
}

// Resource group specific budgets
resource rgBudgets 'Microsoft.Consumption/budgets@2023-11-01' = [for budget in resourceGroupBudgets: {
  name: '${budgetPrefix}-${environment}-${budget.name}'
  properties: {
    category: 'Cost'
    amount: budget.amount
    timeGrain: 'Monthly'
    timePeriod: {
      startDate: '${utcNow('yyyy-MM')}-01'
    }
    filter: {
      dimensions: {
        name: 'ResourceGroupName'
        operator: 'In'
        values: budget.filter.resourceGroups
      }
    }
    notifications: {
      actual_80_percent: {
        enabled: true
        operator: 'GreaterThan'
        threshold: 80
        thresholdType: 'Actual'
        contactEmails: contactEmails
      }
      actual_100_percent: {
        enabled: true
        operator: 'GreaterThan'
        threshold: 100
        thresholdType: 'Actual'
        contactEmails: contactEmails
        contactRoles: ['Owner']
      }
    }
  }
}]

output budgetIds array = [for i in range(0, length(resourceGroupBudgets)): rgBudgets[i].id]
output subscriptionBudgetId string = subscriptionBudget.id
