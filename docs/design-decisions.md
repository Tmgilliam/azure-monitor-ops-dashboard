# Design Decisions (ADRs)

**Document owner:** Dr. Tatianna Gilliam, Cloud & AI Architect  
**Version:** 1.0

---

## ADR-001: One Log Analytics Workspace Per Environment Tier

**Status:** Accepted  
**Date:** 2026-06-08

### Context

1,900 VMs across dozens of application teams need centralized monitoring. Options:
1. One workspace per workload (40+ workspaces)
2. One workspace for everything (prod + non-prod)
3. One workspace per environment tier (Production, Non-Production)

### Decision

One workspace per environment tier.

### Rationale

- **Operational outcome:** Operators answer "how many VMs are unhealthy?" in one query
- Per-workload workspaces force 40 identical queries on the Monday morning call
- Mixed prod/non-prod destroys alert signal — dev VM restarts page production on-call
- 1,900 VMs in one production workspace is manageable with RBAC and resource-scoped queries

### Consequences

- Cross-workload correlation is straightforward within an environment tier
- Workspace ingestion costs are concentrated — requires retention and table plan management
- Application teams query via resource-scoped RBAC, not separate workspaces

---

## ADR-002: Executive and Operations Dashboards Are Separate

**Status:** Accepted  
**Date:** 2026-06-08

### Context

Monitoring dashboards often fail because they serve multiple audiences in one view — executives see too much detail, operators cannot find action items.

### Decision

Two workbooks: Ops Summary (executive) and VM Health (operations). Capacity view is a tab in VM Health.

### Rationale

- **Operational outcome:** VP answers "are we healthy?" in 10 seconds; operator finds runbook in 30 seconds
- Executive view: health counts, SLA %, incident count, top 5 issues — no raw metrics
- Operations view: VM health grid, alert trends, service events, runbook links — no SLA percentages
- Mixing audiences in one dashboard serves nobody

### Consequences

- Two workbooks to maintain (acceptable — different KQL, different audience)
- Executive workbook links to operations workbook for drill-down
- Azure Dashboard pins operations summary for NOC wall

---

## ADR-003: CPU Threshold 85% for 15 Minutes (Sev1, Not Sev0)

**Status:** Accepted  
**Date:** 2026-06-08

### Context

CPU alerting thresholds range from 70% (aggressive) to 95% (permissive). At 1,900 VMs, aggressive thresholds generate hundreds of nightly pages.

### Decision

CPU > 85% averaged over 15 minutes = Sev1 (notify, not page).

### Rationale

- **Operational outcome:** Catches real capacity issues without paging on backup jobs (5–10 min spikes)
- 85% sustained for 15 min indicates a process or capacity problem worth investigating
- False-positive risk: medium (SQL rebuilds, AV scans) — mitigated by maintenance windows
- Heartbeat missing remains Sev0 — unavailability pages, high CPU notifies

### Consequences

- Brief CPU spikes during scheduled tasks do not alert
- Sustained high CPU may indicate need for rightsizing — capacity workbook tracks trend
- Monthly review validates threshold against actual alert-to-action ratio

---

## ADR-004: Auto-Restart Only on Sev0 with Power State Validation

**Status:** Accepted  
**Date:** 2026-06-08

### Context

Auto-remediation can resolve incidents faster or cause larger outages if misapplied.

### Decision

Automated VM restart only when: Sev0 alert + VM power state is "running" + no active maintenance window. Sev1 collects diagnostics only.

### Rationale

- **Operational outcome:** Restarting a stopped VM is destructive; restarting a running-but-unresponsive VM is corrective
- Sev1 alerts (high CPU, low memory) need human judgment — process list before restart
- Every action logs to `OpsAutomationLog_CL` — closed-loop audit for Monday morning call
- Failed restart escalates to Sev0 with notification

### Consequences

- Some Sev0 incidents require manual intervention (VM in unexpected state)
- Runbook complexity is higher than "always restart" — but risk is lower
- Manufacturing parallel: exception handling requires sign-off, not automation alone

---

## ADR-005: Azure Monitor Agent via Policy, Not Manual Deployment

**Status:** Accepted  
**Date:** 2026-06-08

### Context

1,900 VMs cannot have monitoring agents installed manually. Legacy MMA/OMS agents are deprecated.

### Decision

Azure Policy deploys AMA extension to all VMs. Deny VM creation without monitoring agent association.

### Rationale

- **Operational outcome:** 99% heartbeat compliance — same discipline as 98% inventory accuracy
- Policy enforcement prevents "invisible" VMs that exist in Azure but not in monitoring
- DCR association via resource group or tag — scales without per-VM configuration
- Daily heartbeat compliance report to platform team

### Consequences

- Azure Policy deployment is prerequisite to monitoring rollout
- VMs created before policy require remediation wave
- DCE required per region for agent connectivity
