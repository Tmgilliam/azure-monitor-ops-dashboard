# Interview Talk Track — Azure Monitor + Operations Dashboard

**Dr. Tatianna Gilliam** — Cloud & AI Architect  
**Primary interview scenario:** John Durst VP Cloud Architect — "How would you set up monitoring for our 1,900-server environment?"

---

## Opening Frame (30 seconds)

> "I have spent a decade in operations — I know what the Monday morning planning call looks like when the system is healthy versus degraded. Monitoring for 1,900 servers is not about collecting every metric. It is about giving the right person the right answer at the right time: executives get status, operators get action, and the platform team gets auditability."

---

## Question 1: "How would you design data collection?"

**Key points:**

- One Log Analytics workspace per **environment tier** (Production, Non-Production) — not per workload
- Azure Monitor Agent on every VM via Azure Policy — heartbeat compliance target 99%
- Data Collection Rules for standardized telemetry — CPU, memory, disk, events, syslog
- Diagnostic settings on all platform resources for correlated investigation

**Sound bite:**

> "At 1,900 servers, per-workload workspaces fragment the operations view. Your team runs the same health query 40 times instead of once. I ran manufacturing operations at 98% inventory accuracy — that started with everything being visible. In cloud, visibility means every VM reports a heartbeat."

**Follow-up they may ask:** "Why not one workspace for everything?"

> "Mixing production and non-production destroys alert signal. A dev VM restarting nightly should not page your production on-call. Environment-tier separation gives you unified operations visibility without cross-contamination."

---

## Question 2: "How do you avoid alert fatigue?"

**Key points:**

- Four severity tiers with distinct response paths — not everything pages
- Every alert documents false-positive risk and has a monthly review owner
- Alerts firing 3+ times per week without action get tuned or removed
- Maintenance window suppression for planned changes
- Start with Wave 1 — earn trust alert by alert, not 1,900 alerts on day one

**Sound bite:**

> "Alert fatigue is as dangerous as no alerts. When operators learn to ignore the pager, a real Sev0 gets lost in noise. I would rather have 20 actionable alerts than 200 ignored ones. Every alert in this project documents its false-positive risk — because an alert nobody acts on is not monitoring, it is noise."

**Follow-up they may ask:** "How do you decide thresholds?"

> "Thresholds come from operational outcomes, not vendor defaults. CPU at 85% for 15 minutes catches real capacity issues without paging on backup jobs. Disk at 15% gives days of lead time for a ticket — disk full should never page overnight. Heartbeat missing for 5 minutes pages immediately because the VM is invisible."

---

## Question 3: "What dashboards would you build?"

**Key points — this is the executive vs operations distinction:**

| View | Audience | Content | Time to Answer |
|------|----------|---------|----------------|
| **Executive** | VP, IT Director, BU leaders | Health summary, SLA %, incident count, top 5 issues | 10 seconds |
| **Operations** | Cloud ops, NOC, on-call | VM health grid, alert trends, service events, runbook links | 30 seconds to action |
| **Capacity** | Platform team, FinOps | CPU/memory trends, disk growth, days-until-full | Planning horizon |

**Sound bite:**

> "Engineers want every metric. Executives want to know if we are green. Operators want to know what to do next. I build three views — deliberately separated. The executive workbook has no raw CPU charts. The operations workbook has no SLA percentages. Mixing audiences in one dashboard serves nobody."

**Follow-up they may ask:** "What does the Monday morning call look like?"

> "The VP opens the executive workbook: 1,847 healthy, 42 warning, 11 critical. Top issue: SQL-PROD-03 with 6 alerts overnight. The operator opens the operations workbook, clicks that VM, sees memory degrading over 48 hours, opens the runbook. I answer three questions in 60 seconds: how healthy are we, what broke, and what did we do about it."

---

## Question 4: "How do you handle automation?"

**Key points:**

- Automation handles repeatable, low-risk responses — not judgment calls
- Sev0: conditional restart only if VM is running but unresponsive
- Sev1: collect diagnostics first, notify operator, no auto-restart
- Sev2: log and ticket only
- Every action writes to `OpsAutomationLog_CL` — closed-loop audit

**Sound bite:**

> "Automation is not 'automate everything.' It is document the response, log the action, close the loop. In manufacturing, every exception had a runbook with a sign-off sheet. The `vm-restart-runbook.ps1` in this project does the same thing — structured logging, escalation on failure, evidence collection before action."

---

## Question 5: "How would you roll this out across 1,900 servers?"

**Phased approach:**

| Phase | Weeks | Milestone |
|-------|-------|-----------|
| 1 — Foundation | 1–4 | Workspace + AMA + DCR for Wave 1; heartbeat > 95% |
| 2 — Alerting | 5–8 | Alert rules validated; zero false-positive pages in test |
| 3 — Dashboards | 9–10 | Monday call uses workbook, not ad-hoc queries |
| 4 — Scale | 11–12 | Non-prod workspace; diagnostic settings; full estate |

**Sound bite:**

> "You do not flip a switch on 1,900 servers. Wave 1 proves the alerting model. You earn operator trust before you scale. Same approach I used rolling out visibility systems in manufacturing — prove it in one zone, then replicate with confidence."

---

## Closing Statement

> "This project is not a monitoring demo. It is an operations design for 1,900 servers — with the executive view, the operations view, and the audit trail that prove every VM is visible and every exception has an owner. That is the same discipline behind 98% inventory accuracy. Applied to cloud, it means the Monday morning call starts with answers, not questions."

---

## Questions to Ask Them

1. "What does your current Monday morning operations call look like — and who attends?"
2. "Do you have separate production and non-production monitoring today, or is everything in one workspace?"
3. "What is your current alert-to-action ratio — how many alerts result in a documented response?"
4. "Is the bigger risk today — alert fatigue, or blind spots where nobody is watching?"
