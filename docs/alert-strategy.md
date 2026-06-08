# Alert Strategy

**Document owner:** Dr. Tatianna Gilliam, Cloud & AI Architect  
**Scope:** ~1,900 VM Azure environment  
**Version:** 1.0

---

## Purpose

Alerts exist to drive **action**, not to generate notifications. An alert that fires without a documented response is noise. Noise trains operators to ignore the pager — and then a real Sev0 gets lost.

This document defines severity tiers, ownership, routing, and the discipline for preventing alert fatigue at scale.

---

## Severity Tier Definitions

| Tier | Name | Response SLA | Notification | Auto-Remediation | Example |
|------|------|-------------|--------------|------------------|---------|
| **Sev0** | Critical | Acknowledge 5 min; resolve 30 min | SMS + voice + PagerDuty | Conditional restart (runbook) | Heartbeat missing, disk hardware error |
| **Sev1** | Urgent | Acknowledge 30 min; resolve 4 hr | Email + SMS + Teams | Diagnostics collection only | CPU > 85%, memory < 10%, auth failure burst |
| **Sev2** | Warning | Ticket within 8 hr business hours | Email + ITSM webhook | Log only | Disk < 15%, agent version drift |
| **Sev3** | Informational | Weekly review | Log Analytics + dashboard | None | Informational events, compliance reports |

---

## Alert Ownership Model

Every alert rule has three owners:

| Role | Responsibility |
|------|---------------|
| **Alert Owner** | Cloud operations engineer — tunes thresholds, reviews fired alerts monthly |
| **Response Owner** | On-call rotation (Sev0/Sev1) or service desk (Sev2) — executes runbook |
| **Business Owner** | Application team lead — validates false positives, requests threshold changes |

**Monthly review cadence:** Alert owner presents fired-alert report:
- Total fires by rule
- Action taken (%) vs auto-closed (%)
- False positive count
- Recommended tuning

**Rule:** Any alert firing 3+ times per week without documented action is tuned or disabled within 2 weeks.

---

## Alert Routing

```
Alert fires
    │
    ├─ Sev0 → ag-sev0-oncall (SMS, voice, PagerDuty)
    │         + trigger vm-restart-runbook (conditional)
    │
    ├─ Sev1 → ag-sev1-ops (email, SMS, Teams)
    │         + trigger vm-restart-runbook (diagnostics only)
    │
    ├─ Sev2 → ag-sev2-ticketing (ServiceNow/Jira webhook)
    │         + log to OpsAutomationLog_CL
    │
    └─ Sev3 → dashboard only (no notification)
              + weekly digest to ag-platform-leads
```

**Executive rule:** Leadership receives a **weekly digest**, not per-alert notifications. The executive workbook is their real-time view.

---

## Alert Fatigue Prevention

### Design-Time Controls

1. **Sustained thresholds** — CPU > 85% for 15 min, not 1 min
2. **Environment separation** — non-prod alerts never route to production on-call
3. **Maintenance windows** — planned changes suppress alerts during change window
4. **Dynamic thresholds** (Phase 2) — Azure Monitor metric alert dynamic thresholds for seasonal workloads

### Operational Controls

1. **Monthly alert review** — every rule, every owner, every false positive
2. **Alert-to-action ratio** — target ≥ 90% of Sev0/Sev1 alerts result in documented action
3. **Noise budget** — max 5 Sev1 alerts per night without escalation; exceeding triggers review
4. **New alert probation** — new rules start in Sev3 (log only) for 2 weeks before promotion

---

## Metric vs Log Alert Selection

| Use Metric Alerts When | Use Log Alerts (KQL) When |
|------------------------|--------------------------|
| Simple threshold on single metric | Pattern detection across events |
| Low latency required (< 5 min) | Correlation across multiple signals |
| Platform metric available (CPU %) | Guest OS metric (memory %, disk %) |
| False-positive risk is low | Need context (service name, event ID) |

---

## Executive vs Operations Alert Views

| View | What It Shows | What It Hides |
|------|---------------|---------------|
| **Executive workbook** | Alert count by severity (24h/7d), top 5 VMs, SLA impact | Individual alert details, KQL, runbook links |
| **Operations workbook** | Every fired alert with VM context, runbook link, trend | SLA percentages, executive summary metrics |

Operators need to act on alerts. Executives need to know if alert volume is normal. Same data, different views.

---

## Related Documents

- [`monitoring-architecture.md`](monitoring-architecture.md) — Full architecture
- [`../bicep/alert-rules.bicep`](../bicep/alert-rules.bicep) — Deployable alert rules
- [`../kql/vm-health-queries.kql`](../kql/vm-health-queries.kql) — Health detection queries
