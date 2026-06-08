# Case Study: Azure Monitor + Operations Dashboard

**Dr. Tatianna Gilliam** — Cloud & AI Architect (AZ-305 | AI-102 | AZ-104)  
**Target role:** VP Cloud Architect — ~1,900 server enterprise environment

---

## The Business Problem

1,900 servers are migrating to Azure. The engineering team has built landing zones, network topology, and identity integration. But nobody has answered the question the operations team will ask on the first Monday morning after go-live:

**"How do we know if something is wrong — before the business tells us?"**

Without a monitoring strategy, the operations team is flying blind. And alert fatigue from misconfigured thresholds is as dangerous as no alerts at all — operators learn to ignore the pager, and then a real Sev0 gets lost in the noise.

The failure mode I have lived through — in manufacturing and in IT — is the Monday morning planning call where the VP asks *"why didn't we know about this?"* That question means the visibility system failed. Not the technology. The system.

This project prevents that failure mode.

---

## What Makes This Different

I have been the person on the Monday morning operations call. For a decade, I ran operations environments where the metrics were not abstract — they were physical:

- **98% inventory accuracy** — you cannot ship what you cannot locate
- **97% cycle count accuracy** — variance is an exception with an owner, not a spreadsheet surprise
- **100% shipping accuracy** — the customer receives what the system says was shipped

Those numbers were not achieved by accident. They were achieved through **visibility systems, disciplined alerting, and clear ownership of exception resolution.** Every exception had a runbook. Every runbook had a sign-off. Every sign-off closed the loop.

Cloud operations is the same discipline with different infrastructure.

The difference between a monitoring dashboard built for engineers and one built for operational decision-making:

| Engineers Want | Operators Need | Executives Need |
|----------------|----------------|-----------------|
| Every metric | Status + trend + action | Green / yellow / red + confidence |
| Raw CPU charts | VM health grid with runbook links | "Are we healthy?" in 10 seconds |
| Query language access | Alert context and recommended response | SLA metrics and incident count |
| Drill-down freedom | Prioritized issue queue | Top 5 issues for the Monday call |

This project builds all three views — **deliberately separated.** That separation is the proof of operational maturity.

---

## Architecture Summary

### Data Collection
- **One Log Analytics workspace per environment tier** (Production, Non-Production) — not one per workload, not one for everything
- **Azure Monitor Agent** on every VM via Azure Policy — 99% heartbeat compliance target
- **Data Collection Rules** for standardized telemetry: CPU, memory, disk, Windows events, Linux syslog
- **Diagnostic settings** on all platform resources for correlated incident investigation

### Alerting
- **Metric alerts** for fast threshold detection (CPU, disk)
- **Log alerts (KQL)** for patterns metrics miss (service crash loops, auth failures, disk errors)
- **Four severity tiers** with distinct response paths — Sev0 pages, Sev1 notifies, Sev2 tickets, Sev3 logs
- **Monthly alert review** — any alert that fires 3x/week without action gets tuned or removed

### Visualization
- **Executive workbook:** health summary, SLA metrics, incident count, top 5 issues
- **Operations workbook:** VM health grid, alert trends, service events, runbook links
- **Capacity workbook:** CPU/memory trending, disk growth projection, days-until-full

### Automation
- **Azure Automation runbooks** triggered by alerts
- **Structured logging** to `OpsAutomationLog_CL` — every automated action is auditable
- **Decision tree by severity:** Sev0 may restart; Sev1 collects evidence; Sev2 creates ticket

---

## The Manufacturing Parallel

When I achieved 98% inventory accuracy, the system had three properties:

1. **Everything was visible** — if it was not in the system, it did not exist
2. **Exceptions were alerted immediately** — not discovered at month-end reconciliation
3. **Every exception had an owner and a runbook** — not an email thread

Applied to 1,900 Azure VMs:

1. **Heartbeat compliance ≥ 99%** — if the agent is not reporting, the VM is invisible
2. **Sev0/Sev1 alerts fire within 5 minutes** — not discovered when the application team calls
3. **Every alert links to a runbook** — the `vm-restart-runbook.ps1` logs every action for audit

The Monday morning call should answer three questions in under 60 seconds:

1. How many VMs are healthy? (Executive workbook)
2. What broke overnight? (Operations workbook — service events panel)
3. What did we do about it? (OpsAutomationLog_CL — closed-loop audit)

---

## Interview Talk Track

### "How would you set up monitoring for our 1,900-server environment?"

> "I would not start with dashboards. I would start with the Monday morning call.
>
> **First, data collection.** One Log Analytics workspace per environment tier — Production and Non-Production. Not one per workload, because your operations team needs to answer 'how many VMs are unhealthy?' in one query, not forty. Azure Monitor Agent on every VM, deployed via policy, validated daily with a heartbeat compliance report. Target: 99% visibility. If I ran manufacturing operations at 98% inventory accuracy, I am not accepting 80% monitoring coverage in cloud.
>
> **Second, alerting — designed to avoid fatigue.** Four severity tiers. Sev0 pages for heartbeat missing. Sev1 notifies for CPU and memory. Sev2 tickets for disk space. Sev3 logs only. Every alert has a documented false-positive risk and a monthly review. An alert nobody acts on is noise, and noise trains your team to ignore the pager. I would rather have 20 actionable alerts than 200 ignored ones.
>
> **Third, two dashboards — not one.** The executive view shows health summary, SLA metrics, and incident count. An executive should know if we are green in 10 seconds. The operations view shows a VM health grid with alert history, service events, and a link to the runbook. Operators need status, trend, and recommended action — not 400 metrics.
>
> **Fourth, automation with accountability.** Runbooks handle repeatable responses — restart an unresponsive VM, collect a process list, save event logs. But every action logs to a custom table. On the Monday call, I want to answer 'what did the system do about it?' — not just 'what broke?'
>
> **Finally, phased rollout.** Phase 1: workspace and agents for Wave 1. Phase 2: alerts validated in test with zero false-positive pages. Phase 3: workbooks for the Monday call. Phase 4: diagnostic settings and non-prod isolation. You do not turn on 1,900 alerts on day one — you earn trust alert by alert."

---

## Artifacts in This Repository

| Artifact | Demonstrates |
|----------|-------------|
| [`docs/monitoring-architecture.md`](../docs/monitoring-architecture.md) | Full architecture — data, alerting, visualization, automation |
| [`kql/vm-health-queries.kql`](../kql/vm-health-queries.kql) | Production queries an operator inherits |
| [`bicep/log-analytics-workspace.bicep`](../bicep/log-analytics-workspace.bicep) | Deployable workspace + DCR infrastructure |
| [`bicep/alert-rules.bicep`](../bicep/alert-rules.bicep) | Alert rules with documented thresholds and false-positive risk |
| [`runbooks/vm-restart-runbook.ps1`](../runbooks/vm-restart-runbook.ps1) | Alert-driven remediation with closed-loop logging |
| [`workbooks/ops-summary-workbook.json`](../workbooks/ops-summary-workbook.json) | Executive dashboard |
| [`workbooks/vm-health-workbook.json`](../workbooks/vm-health-workbook.json) | Operations dashboard |

---

## Outcome

This project demonstrates that monitoring for 1,900 servers is not a tooling exercise — it is an **operations design exercise.** The architecture, queries, alerts, runbooks, and dashboards are built for the people who run the business: the VP who needs a health answer in 10 seconds, the operator who needs to know what to do next, and the platform team who needs to prove that every VM is visible and every exception has an owner.

That is the same discipline that produced 98% inventory accuracy. Applied to cloud.
