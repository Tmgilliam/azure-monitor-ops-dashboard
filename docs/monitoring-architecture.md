# Azure Monitor Operations Architecture

**Document owner:** Dr. Tatianna Gilliam, Cloud & AI Architect  
**Scope:** Enterprise Azure environment — ~1,900 virtual machines  
**Classification:** Architecture / Operations Design  
**Version:** 1.0

---

## Executive Summary

Migrating 1,900 servers to Azure without a monitoring strategy means the operations team is flying blind on the Monday morning planning call. Misconfigured alerts create fatigue; missing alerts create incidents nobody saw coming. Both failure modes cost the business confidence.

This document defines the monitoring architecture for a large-scale Azure VM estate. Every layer maps to an operational outcome: **collect the right data, alert the right people, show the right view to the right audience, and automate the repeatable response.**

> **Design principle:** A monitoring dashboard built for engineers shows every metric with no context. A monitoring system built for operations shows status, trend, and recommended action. Executives need a health summary with SLA confidence. Operators need a VM health grid with alert history and runbook links. This architecture delivers all three — deliberately separated.

---

## Architecture Overview

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                        VISUALIZATION LAYER                                   │
│  ┌─────────────────────┐  ┌─────────────────────┐  ┌───────────────────┐  │
│  │ Executive Workbook  │  │ Operations Workbook │  │ Capacity Workbook │  │
│  │ Health summary      │  │ VM health grid      │  │ Growth projection │  │
│  │ SLA / incident count│  │ Alert trends        │  │ CPU/memory trend  │  │
│  │ Severity breakdown  │  │ Top issues + action │  │ Headroom forecast │  │
│  └─────────────────────┘  └─────────────────────┘  └───────────────────┘  │
│  Azure Dashboard (pinned at-a-glance charts for NOC wall / Teams channel) │
└─────────────────────────────────────────────────────────────────────────────┘
                                      ▲
                                      │ queries
┌─────────────────────────────────────────────────────────────────────────────┐
│                          ALERTING LAYER                                      │
│  Metric Alerts: CPU, disk (platform/guest)  │  Log Alerts (KQL): patterns  │
│  Sev0: page on-call  │  Sev1: urgent notify  │  Sev2: ticket  │  Sev3: log │
│  Action Groups → email, SMS, webhook (ServiceNow/Jira), ITSM connector      │
└─────────────────────────────────────────────────────────────────────────────┘
                                      ▲
                                      │ evaluates
┌─────────────────────────────────────────────────────────────────────────────┐
│                       DATA COLLECTION LAYER                                  │
│  Log Analytics Workspace (Production / Non-Production)                       │
│  ┌──────────────┐  ┌────────────────────┐  ┌─────────────────────────────┐ │
│  │ Azure Monitor│  │ Data Collection    │  │ Diagnostic Settings         │ │
│  │ Agent (AMA)  │  │ Rules (DCR)        │  │ Platform metrics + logs     │ │
│  │ VM telemetry │  │ CPU/mem/disk/events│  │ All Azure PaaS resources    │ │
│  └──────────────┘  └────────────────────┘  └─────────────────────────────┘ │
└─────────────────────────────────────────────────────────────────────────────┘
                                      ▲
                                      │ triggers
┌─────────────────────────────────────────────────────────────────────────────┐
│                        AUTOMATION LAYER                                      │
│  Azure Automation Runbooks: restart, snapshot, escalate                     │
│  Alert → Runbook → Log Analytics custom table (closed-loop audit trail)     │
└─────────────────────────────────────────────────────────────────────────────┘
```

---

## 1. Data Collection Layer

### 1.1 Log Analytics Workspace Design

**Recommendation: one workspace per environment tier — not one per workload, not one for everything.**

| Workspace | Scope | Retention | Rationale |
|-----------|-------|-----------|-----------|
| `law-ops-prod-*` | All production VMs and platform resources | 90 days (configurable) | Production incident correlation requires unified query surface; 1,900 VMs in one workspace is operationally manageable with proper RBAC |
| `law-ops-nonprod-*` | Dev, test, staging | 30–60 days | Lower retention reduces cost; prevents non-prod noise from polluting production alert rules |

**Why not one workspace per workload?** At 1,900 servers across dozens of application teams, per-workload workspaces fragment the operations view. The Monday morning call asks "how many VMs are unhealthy?" — not "how is the ERP workspace doing?" Fragmented workspaces force operators to run the same query 40 times.

**Why not one workspace for everything?** Mixing production and non-production destroys alert signal quality. A dev VM restarting nightly should not page the production on-call.

**Operational outcome:** Operators query one production workspace and get a complete health picture. Executives see aggregated SLA metrics without cross-workspace math.

### 1.2 Azure Monitor Agent (AMA)

AMA replaces legacy Microsoft Monitoring Agent (MMA) and Log Analytics Agent (OMS). For a 1,900-VM estate:

| Requirement | Implementation |
|-------------|----------------|
| **Deployment** | Azure Policy: deploy AMA extension to all VMs; deny creation of VMs without monitoring agent |
| **Connectivity** | Data Collection Endpoints (DCE) per region for Private Link / firewall scenarios |
| **Migration** | Wave-based MMA removal after AMA validation per migration wave |
| **Validation** | Daily Heartbeat query: VMs without heartbeat in 15 minutes → compliance report to platform team |

**Operational outcome:** Every VM reports telemetry within 5 minutes of deployment. No "invisible" servers in the inventory — the same discipline that drove 98% inventory accuracy in manufacturing applied to cloud asset visibility.

### 1.3 Data Collection Rules (DCR)

DCRs define **what** to collect and **where** to send it. Standard production DCR for VM telemetry:

| Data Source | Collection Detail | Operational Purpose |
|-------------|-------------------|---------------------|
| **Performance counters** | CPU %, available memory %, disk free %, disk I/O | Capacity and health alerts |
| **Windows Event Logs** | System (Error, Warning), Application (Error), Service Control Manager | Service crash detection, auth failures |
| **Linux syslog** | daemon, auth, syslog facilities | Linux service health, SSH brute-force detection |
| **Dependencies** | VM Insights map (optional per tier) | Troubleshooting dependency failures |

DCR association is scoped to resource groups or tags — not individual VMs. Tag-based association (`Environment=Production`, `MonitoringProfile=Standard`) scales to 1,900 servers without per-VM configuration drift.

### 1.4 Diagnostic Settings

All Azure platform resources (Key Vault, Storage, SQL, App Service, Load Balancer, NSG) send platform metrics and resource logs to the environment-appropriate workspace via diagnostic settings deployed at subscription scope through Azure Policy.

**Operational outcome:** When a VM alert fires, operators can correlate guest OS metrics (AMA) with platform resource logs (diagnostic settings) in a single KQL query — no portal-hopping during an incident.

---

## 2. Alerting Layer

### 2.1 Metric Alerts

Metric alerts evaluate platform and guest metrics at regular intervals. They are fast, low-latency, and ideal for threshold breaches.

| Alert | Condition | Severity | Operational Rationale |
|-------|-----------|----------|----------------------|
| **CPU sustained high** | Avg CPU > 85% for 15 min | Sev1 | Sustained CPU indicates capacity issue or runaway process — 15 min window avoids paging on backup jobs |
| **Memory pressure** | Available memory < 10% | Sev1 | Memory exhaustion causes service crashes before CPU spikes — early warning prevents outage |
| **Disk space low** | Free disk < 15% | Sev2 | Disk full is predictable — ticket workflow with 15% threshold provides days of lead time |
| **VM unavailable** | Heartbeat missing 5 min | Sev0 | No heartbeat = VM down or agent failure — page immediately |

### 2.2 Log Alerts (KQL)

Log alerts detect **patterns that metrics miss**:

| Pattern | KQL Detection | Severity | Why Metrics Fail |
|---------|---------------|----------|------------------|
| **Repeated auth failures** | 10+ Event ID 4625 in 5 min | Sev1 | Individual failures are below CPU threshold |
| **Service crash loop** | Event ID 7034/7036 repeating | Sev1 | Service restarts may not spike CPU |
| **Disk errors** | Event ID 7, 11, 15 in System log | Sev0 | SMART errors precede disk failure by hours/days |
| **Agent compliance gap** | Heartbeat missing for tagged VMs | Sev2 | Inventory accuracy — unmonitored VM is invisible risk |

### 2.3 Alert Severity Tiers

| Tier | Name | Response | Notification | Example |
|------|------|----------|--------------|---------|
| **Sev0** | Critical | Page on-call immediately; war room if unresolved in 15 min | SMS + phone + PagerDuty | VM heartbeat missing, disk hardware error |
| **Sev1** | Urgent | Notify on-call; acknowledge within 30 min | Email + SMS + Teams | CPU > 85%, memory < 10%, auth failure burst |
| **Sev2** | Warning | Create ticket; resolve within business day | Email + ITSM webhook | Disk < 15%, non-critical service stop |
| **Sev3** | Informational | Log only; weekly review | Log Analytics + dashboard | Agent version drift, informational events |

**Alert fatigue prevention:** Every alert rule documents its false-positive risk and has an owner who reviews fired alerts monthly. Alerts that fire more than 3x/week without action are tuned or removed. An alert nobody acts on is noise — and noise trains operators to ignore Sev0.

### 2.4 Action Groups

| Action Group | Audience | Channels | Used By |
|--------------|----------|----------|---------|
| `ag-sev0-oncall` | Primary on-call rotation | SMS, voice, PagerDuty webhook | Sev0 alerts |
| `ag-sev1-ops` | Cloud operations team | Email, Teams, SMS | Sev1 alerts |
| `ag-sev2-ticketing` | Service desk / ITSM | ServiceNow/Jira webhook | Sev2 alerts |
| `ag-platform-leads` | VP Cloud, platform architects | Email (digest only) | Weekly executive summary — not per-alert |

**Operational outcome:** The right person learns about the right problem through the right channel. Executives get a weekly digest, not 200 overnight emails.

---

## 3. Visualization Layer

### 3.1 Executive View — Ops Summary Workbook

**Audience:** VP Cloud Architect, IT Director, business unit leaders  
**Refresh:** Auto-refresh every 15 minutes; pinned to leadership Teams channel

| Panel | Content | Business Question |
|-------|---------|-------------------|
| **Health summary** | Count of VMs: Healthy / Warning / Critical | "Are we green?" |
| **SLA metrics** | % VMs meeting CPU/memory/disk thresholds | "Are we meeting our operational SLA?" |
| **Incident count** | Alerts fired by severity (24h / 7d) | "How noisy was last night?" |
| **Top issues** | Top 5 VMs by alert count with trend arrow | "What should I ask about on the Monday call?" |
| **Agent compliance** | % VMs reporting heartbeat | "Do we have full visibility?" |

**Design rule:** No raw metrics. No KQL. Status colors, trend arrows, and counts. An executive should answer "how are we doing?" in 10 seconds.

### 3.2 Operations View — VM Health Workbook

**Audience:** Cloud operations engineers, NOC, shift leads  
**Refresh:** Auto-refresh every 5 minutes

| Panel | Content | Operational Question |
|-------|---------|---------------------|
| **VM health grid** | Every VM: CPU, memory, disk, heartbeat, health state | "Which VMs need my attention right now?" |
| **Alert trends** | Alerts by severity over 24h/7d | "Are we getting noisier or quieter?" |
| **Top issues** | VMs with most alerts + linked runbook | "What do I do about it?" |
| **Service events** | Recent Event ID 7034/7036 service stops | "What services crashed overnight?" |
| **Drill-down** | Click VM → performance trend → event log | "What happened before the alert fired?" |

**Design rule:** Every red cell links to a runbook. Operators should never wonder "what do I do next?"

### 3.3 Capacity View

| Panel | Content | Planning Question |
|-------|---------|-------------------|
| **CPU trending** | 30-day CPU average by VM / resource group | "Who needs rightsizing?" |
| **Memory trending** | Available memory trend | "Who will run out of RAM first?" |
| **Disk growth** | Free space trend with days-until-full projection | "When do I need to expand storage?" |
| **Growth projection** | Linear extrapolation by workload tier | "When do I need to buy more capacity?" |

### 3.4 Azure Dashboard

Pin 4–6 charts from workbooks to a shared Azure Dashboard for NOC wall displays and Teams tab embedding. Dashboard shows operations view summary only — not executive SLA panels.

---

## 4. Automation Layer

### 4.1 Azure Automation Runbooks

Alert-driven automation handles **repeatable, low-risk responses** so operators focus on judgment calls:

| Trigger | Runbook | Action | Escalation |
|---------|---------|--------|------------|
| VM heartbeat missing (Sev0) | `vm-restart-runbook` | Check power state → restart if running but unresponsive | If restart fails → re-fire as Sev0 with escalation tag |
| CPU > 85% (Sev1) | `vm-restart-runbook` | Collect process list + event log snapshot → store in blob | If runaway process found → page engineer |
| Disk < 15% (Sev2) | `disk-cleanup-runbook` | Log disk usage by directory → ticket with data | No auto-delete — visibility only |
| Service crash loop (Sev1) | `service-restart-runbook` | Attempt service restart once → log result | Second failure within 1h → Sev0 |

### 4.2 Auto-Remediation Decision Tree

Auto-remediation is not "automate everything." It is **document the response, log the action, close the loop** — the same runbook discipline applied in manufacturing operations.

```
Alert fires
    │
    ├─ Sev0 → Page human FIRST (or parallel: gather diagnostics)
    │         Auto-restart only if: VM running + heartbeat missing + no maintenance window
    │         Always: log action to Log Analytics custom table
    │
    ├─ Sev1 → Collect diagnostics (process list, events) → store evidence
    │         Auto-restart only if: runbook policy allows + change window open
    │         Always: notify action group with diagnostic link
    │
    └─ Sev2 → Create ticket with context → no automated destructive action
              Always: log to custom table for weekly review
```

**Operational outcome:** Every automated action is auditable. The Monday morning call can answer "what did the system do about it?" — not just "what broke?"

### 4.3 Custom Log Analytics Table

All runbooks write structured entries to `OpsAutomationLog_CL`:

| Field | Purpose |
|-------|---------|
| `AlertId` | Correlation to fired alert |
| `VmName` | Affected resource |
| `ActionTaken` | Restart, snapshot, escalate, skipped |
| `Outcome` | Success, failed, escalated |
| `OperatorOverride` | Manual intervention flag |

This closed loop is the cloud equivalent of the sign-off sheet on a warehouse exception — accountability is built in.

---

## 5. RBAC and Access Model

| Role | Access | Rationale |
|------|--------|-----------|
| **Monitoring Reader** | Workbooks, dashboards, alert history | Executives and BU leaders — read only |
| **Monitoring Contributor** | Create/edit alert rules, runbooks | Cloud operations team |
| **Log Analytics Reader** | Query logs, no configuration | Application team troubleshooting (scoped to their VMs via resource RBAC) |
| **Automation Operator** | Execute runbooks | On-call engineers |

---

## 6. Implementation Phases

| Phase | Scope | Duration | Operational Milestone |
|-------|-------|----------|------------------------|
| **Phase 1** | Production workspace + AMA + DCR for Wave 1 VMs | Weeks 1–4 | Heartbeat compliance > 95% |
| **Phase 2** | Alert rules + action groups + runbooks | Weeks 5–8 | Sev0/Sev1 alerts validated with zero false-positive pages in test |
| **Phase 3** | Operations + executive workbooks | Weeks 9–10 | Monday morning call uses workbook, not ad-hoc queries |
| **Phase 4** | Diagnostic settings + non-prod workspace | Weeks 11–12 | Full platform visibility; non-prod isolated |

---

## 7. Success Metrics

| Metric | Target | Manufacturing Parallel |
|--------|--------|------------------------|
| **Heartbeat compliance** | ≥ 99% of tagged VMs | 98% inventory accuracy — you cannot monitor what you cannot see |
| **Alert actionability** | ≥ 90% of Sev0/Sev1 alerts result in documented action | Every exception has an owner |
| **Mean time to detect** | < 5 minutes for VM unavailable | Visibility systems, not heroics |
| **Executive dashboard adoption** | Leadership reviews ops summary weekly | Same discipline as cycle count review |
| **Alert noise ratio** | < 5% of alerts auto-closed as false positive | Tuned thresholds, not disabled monitoring |

---

## Related Documents

- [`alert-strategy.md`](alert-strategy.md) — Severity definitions, ownership, fatigue prevention
- [`runbook-template.md`](runbook-template.md) — Standard response documentation
- [`design-decisions.md`](design-decisions.md) — ADRs for workspace topology, threshold selection
- [`../kql/vm-health-queries.kql`](../kql/vm-health-queries.kql) — Production health queries
- [`../portfolio/case-study.md`](../portfolio/case-study.md) — Business context and interview narrative
