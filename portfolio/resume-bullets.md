# Resume Bullets — Azure Monitor + Operations Dashboard

**Dr. Tatianna Gilliam** — Cloud & AI Architect (AZ-305 | AI-102 | AZ-104)

---

## VP / Solutions Architect Level

- Architected enterprise monitoring strategy for 1,900-server Azure migration — Log Analytics workspace topology, Azure Monitor Agent deployment via policy, and Data Collection Rules standardizing telemetry across production and non-production tiers; achieved 99% heartbeat compliance target through inventory-style visibility discipline.

- Designed dual-audience operational dashboard framework separating executive health summaries (SLA metrics, incident count, top issues) from operations VM health grids (alert context, service events, runbook links) — enabling Monday morning planning calls to answer "are we healthy?" in 10 seconds and "what do I do?" in 30 seconds.

- Established four-tier alert severity model (Sev0–Sev3) with documented false-positive risk, monthly review cadence, and Action Group routing to on-call, ITSM, and leadership digest channels — reducing alert fatigue while maintaining < 5-minute mean time to detect for VM unavailability.

---

## Cloud Operations / SRE Level

- Authored production KQL query library and Azure Monitor Workbooks for VM CPU, memory, disk, and service health detection across 1,900 VMs — including linear disk consumption extrapolation for capacity planning and executive health-state aggregation queries.

- Implemented Infrastructure-as-Code alert rules (Bicep) for CPU (> 85% / 15 min), memory (< 10% available), disk (< 15% free), and heartbeat-missing (5 min) conditions — each with operational threshold rationale, false-positive mitigation, and parameterized Action Group integration.

- Built Azure Automation runbook (`vm-restart-runbook.ps1`) with severity-based decision tree: Sev0 conditional restart with escalation on failure, Sev1 diagnostic snapshot to blob storage with operator notification, and structured closed-loop logging to Log Analytics custom table for audit compliance.
