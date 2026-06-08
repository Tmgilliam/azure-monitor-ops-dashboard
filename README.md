# Azure Monitor + Operations Dashboard

**Owner:** Dr. Tatianna Gilliam — Cloud & AI Architect (AZ-305 | AI-102 | AZ-104)  
**Use case:** Operational monitoring for ~1,900 Azure VMs — designed for the people who run the business, not just the engineers who built it.

---

## What This Project Demonstrates

Monitoring is an **operations discipline**, not a dashboard exercise. This project shows how a VP Cloud Architect designs data collection, alerting, visualization, and auto-remediation for a 1,900-server estate — with separate views for executives (status, SLA, trend) and operators (health grid, alert context, recommended action).

The architecture reflects a decade of operations leadership: 98% inventory accuracy, 97% cycle count accuracy, and 100% shipping accuracy were achieved through visibility systems, disciplined alerting, and clear ownership of exception resolution. The same principles apply to cloud operations.

---

## Repository Structure

| Path | Purpose |
|------|---------|
| [`docs/monitoring-architecture.md`](docs/monitoring-architecture.md) | Core monitoring architecture — data, alerting, visualization, automation |
| [`docs/alert-strategy.md`](docs/alert-strategy.md) | Severity tiers, ownership model, alert fatigue prevention |
| [`docs/runbook-template.md`](docs/runbook-template.md) | Standard runbook template for operational response |
| [`docs/design-decisions.md`](docs/design-decisions.md) | Architecture Decision Records (ADRs) |
| [`workbooks/`](workbooks/) | Azure Monitor Workbooks — executive and operations views |
| [`bicep/`](bicep/) | Log Analytics workspace, DCR, alert rules, diagnostic settings |
| [`kql/`](kql/) | Production KQL queries for VM health, performance, and security |
| [`runbooks/`](runbooks/) | Azure Automation runbooks for alert-driven remediation |
| [`portfolio/`](portfolio/) | Case study, interview talk track, resume bullets |

---

## Quick Start

### Deploy Log Analytics workspace and data collection

```bash
az deployment group create \
  --resource-group rg-monitoring-prod \
  --template-file bicep/log-analytics-workspace.bicep \
  --parameters \
    workspaceName=law-ops-prod-eastus \
    retentionInDays=90 \
    vmResourceGroupName=rg-vms-prod
```

### Deploy alert rules

```bash
az deployment group create \
  --resource-group rg-monitoring-prod \
  --template-file bicep/alert-rules.bicep \
  --parameters \
    logAnalyticsWorkspaceName=law-ops-prod-eastus \
    actionGroupId=/subscriptions/<sub-id>/resourceGroups/rg-monitoring-prod/providers/Microsoft.Insights/actionGroups/ag-ops-oncall
```

### Deploy diagnostic settings (platform logs)

```bash
az deployment group create \
  --resource-group rg-monitoring-prod \
  --template-file bicep/diagnostic-settings.bicep \
  --parameters \
    targetResourceId=<resource-id> \
    logAnalyticsWorkspaceId=<workspace-resource-id>
```

### Import workbooks

Upload `workbooks/vm-health-workbook.json` and `workbooks/ops-summary-workbook.json` via Azure Portal → Monitor → Workbooks → + New → Advanced Editor → paste JSON.

---

## Dashboard Audience Model

| Audience | View | Questions Answered |
|----------|------|-------------------|
| **Executive** | Ops Summary Workbook | Are we healthy? How many incidents? Are we meeting SLA? |
| **Operations** | VM Health Workbook | Which VMs need attention? What is the trend? What action do I take? |
| **Capacity Planning** | Capacity tab in VM Health Workbook | Where is growth? When do we run out of headroom? |

> Engineers want every metric. Operators need status, trend, and recommended action. Executives need a green/yellow/red answer with confidence. This project builds all three — deliberately separated.

---

## Interview Context

This project supports VP Cloud Architect conversations where leadership asks: *"How would you set up monitoring for our 1,900-server environment?"* See [`portfolio/case-study.md`](portfolio/case-study.md) and [`portfolio/interview-talk-track.md`](portfolio/interview-talk-track.md).

---

## Certifications Referenced

- **AZ-305** — Azure Solutions Architect (monitoring architecture, Landing Zone integration)
- **AI-102** — Azure AI Engineer (anomaly detection, intelligent alerting patterns)
- **AZ-104** — Azure Administrator (Log Analytics, alerts, Automation, Workbooks)
