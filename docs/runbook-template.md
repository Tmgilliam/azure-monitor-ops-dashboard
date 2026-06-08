# Runbook Template

**Document owner:** Dr. Tatianna Gilliam, Cloud & AI Architect  
**Purpose:** Standard template for operational response documentation

---

## Runbook: [Alert Name]

| Field | Value |
|-------|-------|
| **Alert Rule** | `alert-vm-[name]-sev[N]` |
| **Severity** | Sev0 / Sev1 / Sev2 |
| **Alert Owner** | [Cloud Ops Engineer] |
| **Response Owner** | [On-call / Service Desk] |
| **Automation** | `vm-restart-runbook.ps1` / Manual / None |
| **Last Reviewed** | YYYY-MM-DD |

---

## 1. What This Alert Detects

[One paragraph: what condition triggers this alert and what it means operationally.]

**Example:** VM heartbeat missing for 5 minutes. The VM is either down, the network path is broken, or the Azure Monitor Agent has stopped. The VM is invisible to monitoring until resolved.

---

## 2. Threshold Rationale

| Parameter | Value | Why |
|-----------|-------|-----|
| Threshold | [e.g., 85% CPU] | [Operational reason] |
| Evaluation window | [e.g., 15 min] | [Why this duration] |
| False-positive risk | Low / Medium / High | [Known causes of false positives] |

---

## 3. Operational Decision Tree

```
Alert fires
    │
    ├─ Is this a planned maintenance window?
    │   └─ YES → Suppress alert; log in change record
    │
    ├─ Is the VM intentionally stopped?
    │   └─ YES → Investigate why alert fired; do not restart
    │
    ├─ [Severity-specific action path]
    │   └─ ...
    │
    └─ Always: Log action to OpsAutomationLog_CL
```

---

## 4. Response Steps

### Immediate (0–5 minutes)

1. [ ] Acknowledge alert in PagerDuty / Teams
2. [ ] Open Operations Workbook → locate VM in health grid
3. [ ] Check power state in Azure Portal

### Investigation (5–15 minutes)

1. [ ] Review VM performance trend (last 4 hours)
2. [ ] Check recent service events (Event ID 7034/7036)
3. [ ] Review change calendar for recent deployments

### Remediation (15–30 minutes)

1. [ ] Execute runbook or manual steps per decision tree
2. [ ] Verify heartbeat restored / metric normalized
3. [ ] Document action in ticket

### Close-Out

1. [ ] Log action to OpsAutomationLog_CL (automated if runbook)
2. [ ] Update ticket with root cause and resolution
3. [ ] If false positive: create tuning request for alert owner

---

## 5. Escalation Path

| Condition | Escalate To | Method |
|-----------|-------------|--------|
| No resolution in 30 min (Sev0) | Platform lead | Phone + Teams |
| Restart failed | On-call secondary | PagerDuty escalation |
| Recurring within 24h | Application team lead | Email + ticket |

---

## 6. Post-Incident Review Triggers

- Same alert fires 3+ times in 24 hours on same VM
- Auto-remediation failed
- Business impact reported before alert fired (detection gap)

---

## Manufacturing Parallel

Every runbook in this template follows the same discipline applied to achieve 98% inventory accuracy:

1. **Document the response** — no tribal knowledge
2. **Log the action** — closed-loop audit trail
3. **Close the loop** — sign-off with root cause

The cloud equivalent is `OpsAutomationLog_CL` + ticket resolution + monthly alert review.
