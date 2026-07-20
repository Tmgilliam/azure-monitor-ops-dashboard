# Azure Enterprise Operations Platform

**Enterprise-grade Azure monitoring, operations, and platform engineering for ~1,900+ VMs**

**Owner:** Dr. Tatianna Gilliam — Cloud & AI Architect (AZ-305 | AI-102 | AZ-104)

---

## Overview

This repository contains a comprehensive Azure operations platform designed for multimillion-dollar enterprise deployments. It implements cutting-edge cloud-native patterns including:

- **Zero-Trust Networking** — Hub-spoke topology with Azure Firewall, private endpoints, and network segmentation
- **AIOps** — ML-powered anomaly detection, predictive scaling, and intelligent alerting
- **Platform Engineering** — Backstage integration, OpenTelemetry, and self-service infrastructure
- **FinOps** — Automated cost management, budgets, and optimization recommendations
- **Chaos Engineering** — Azure Chaos Studio experiments for resilience validation
- **GitOps** — Infrastructure-as-Code with automated CI/CD pipelines

---

## Architecture

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                           ENTERPRISE AZURE PLATFORM                          │
├─────────────────────────────────────────────────────────────────────────────┤
│  ┌───────────────┐  ┌───────────────┐  ┌───────────────┐  ┌──────────────┐ │
│  │   Hub VNet    │  │  Monitoring   │  │   Security    │  │   Compute    │ │
│  │               │  │    Spoke      │  │    Spoke      │  │    Spoke     │ │
│  │ • Firewall    │  │               │  │               │  │              │ │
│  │ • Bastion     │  │ • Log         │  │ • Key Vault   │  │ • 1900+ VMs  │ │
│  │ • VPN GW      │  │   Analytics   │  │ • Defender    │  │ • AKS        │ │
│  │ • Private     │  │ • App         │  │ • Sentinel    │  │ • Functions  │ │
│  │   Endpoints   │  │   Insights    │  │ • Compliance  │  │ • Automation │ │
│  └───────┬───────┘  └───────┬───────┘  └───────┬───────┘  └──────┬───────┘ │
│          │                  │                  │                  │         │
│          └──────────────────┴──────────────────┴──────────────────┘         │
│                                    │                                         │
│  ┌─────────────────────────────────┴─────────────────────────────────────┐  │
│  │                        OBSERVABILITY LAYER                             │  │
│  │  • OpenTelemetry Collector    • Grafana Dashboards   • AIOps ML       │  │
│  │  • Data Collection Rules      • KQL Queries          • Anomaly Detect │  │
│  └───────────────────────────────────────────────────────────────────────┘  │
└─────────────────────────────────────────────────────────────────────────────┘
```

---

## Repository Structure

```
├── infra/                          # Infrastructure as Code
│   ├── bicep/                      # Bicep modules and deployments
│   │   ├── main.bicep              # Subscription-scope main deployment
│   │   ├── modules/
│   │   │   ├── monitoring/         # Log Analytics, App Insights, DCR, alerts
│   │   │   ├── networking/         # Hub-spoke, Firewall, Bastion, DNS
│   │   │   ├── security/           # Key Vault, Defender, compliance
│   │   │   ├── compute/            # Automation, Functions, Chaos Studio
│   │   │   ├── identity/           # Managed identities, RBAC, federation
│   │   │   └── governance/         # Azure Policy, budgets, cost management
│   │   └── environments/           # Environment-specific parameters
│   │       ├── dev/
│   │       ├── staging/
│   │       └── prod/
│   └── terraform/                  # Terraform alternative (modules mirrored)
│
├── src/                            # Application code
│   └── functions/                  # Azure Functions for auto-remediation
│       ├── alert-processor/        # Alert enrichment and routing
│       ├── auto-remediation/       # Self-healing automation
│       └── cost-optimizer/         # FinOps automation
│
├── observability/                  # Observability configurations
│   ├── opentelemetry/              # OTel collector config
│   ├── grafana-dashboards/         # Grafana dashboard JSON
│   └── prometheus-rules/           # Prometheus alerting rules
│
├── platform-engineering/           # Platform engineering artifacts
│   ├── backstage/                  # Service catalog definitions
│   ├── crossplane/                 # Kubernetes-native IaC
│   └── argo-workflows/             # GitOps workflow templates
│
├── security/                       # Security configurations
│   ├── sentinel/                   # Microsoft Sentinel analytics rules
│   ├── defender/                   # Defender for Cloud policies
│   └── compliance/                 # Compliance frameworks
│
├── policies/                       # Policy as Code
│   ├── opa/                        # Open Policy Agent Rego policies
│   └── azure-policy/               # Custom Azure Policy definitions
│
├── chaos-engineering/              # Resilience testing
│   ├── azure-chaos-studio/         # Chaos experiments
│   └── litmus/                     # Litmus chaos experiments
│
├── finops/                         # Financial operations
│   ├── budgets/                    # Budget definitions
│   ├── recommendations/            # Cost optimization rules
│   └── reports/                    # Cost reporting templates
│
├── aiops/                          # AI for Operations
│   ├── anomaly-detection/          # ML pipeline for anomaly detection
│   ├── intelligent-alerts/         # Smart alert correlation
│   └── predictive-scaling/         # Capacity prediction models
│
├── .github/workflows/              # CI/CD pipelines
│   ├── infrastructure-deploy.yml   # IaC deployment pipeline
│   └── function-app-deploy.yml     # Function App deployment
│
├── scripts/                        # Operational scripts
│   ├── deployment/                 # Deployment automation
│   ├── migration/                  # Migration utilities
│   └── maintenance/                # Maintenance runbooks
│
├── docs/                           # Documentation
├── bicep/                          # Legacy Bicep (monitoring-specific)
├── kql/                            # Production KQL queries
├── workbooks/                      # Azure Monitor Workbooks
└── runbooks/                       # Azure Automation runbooks
```

---

## Quick Start

### Prerequisites

- Azure CLI 2.50+ with Bicep extension
- Azure subscription with Contributor access
- GitHub Actions or Azure DevOps for CI/CD

### Development Environment

```bash
# Open in VS Code with Dev Container
code .

# Or manually install dependencies
az bicep install
pip install -r src/functions/requirements.txt
```

### Deploy Infrastructure

```bash
# Validate templates
./scripts/deployment/validate-and-deploy.sh -e dev -a validate

# Preview changes (what-if)
./scripts/deployment/validate-and-deploy.sh -e dev -a what-if

# Deploy to development
./scripts/deployment/validate-and-deploy.sh -e dev -a deploy

# Deploy to production (requires confirmation)
./scripts/deployment/validate-and-deploy.sh -e prod -a deploy
```

### Using Azure CLI Directly

```bash
# Deploy to dev environment
az deployment sub create \
  --location eastus \
  --template-file infra/bicep/main.bicep \
  --parameters infra/bicep/environments/dev/main.bicepparam

# Deploy to production
az deployment sub create \
  --location eastus \
  --template-file infra/bicep/main.bicep \
  --parameters infra/bicep/environments/prod/main.bicepparam
```

---

## Key Features

### 1. Zero-Trust Networking

- **Hub-Spoke Topology** — Centralized connectivity with Azure Firewall
- **Private Endpoints** — All PaaS services use private connectivity
- **Network Segmentation** — Isolated workload subnets with NSGs
- **Azure Bastion** — Secure VM access without public IPs

### 2. Enterprise Monitoring

- **Log Analytics** — Central telemetry with 365-day retention (prod)
- **Azure Monitor Agent** — Modern data collection with DCR
- **Application Insights** — Distributed tracing with workspace integration
- **Microsoft Sentinel** — SIEM for security analytics (prod)

### 3. AIOps & Intelligent Operations

- **Anomaly Detection** — ML-powered detection using Isolation Forest, Prophet, LSTM
- **Predictive Alerts** — Pattern-based alerting for memory leaks, CPU anomalies
- **Auto-Remediation** — Function Apps for self-healing automation
- **Smart Correlation** — Multi-metric anomaly detection

### 4. Platform Engineering

- **Backstage Catalog** — Service discovery and documentation
- **OpenTelemetry** — Vendor-neutral observability
- **GitOps Workflows** — Automated infrastructure provisioning
- **Dev Containers** — Consistent development environments

### 5. Security & Compliance

- **Defender for Cloud** — Workload protection with P2 plan
- **Azure Policy** — Governance enforcement at scale
- **OPA Policies** — Pre-deployment compliance validation
- **Sentinel Analytics** — Threat detection rules

### 6. FinOps & Cost Management

- **Budgets** — Multi-level budget alerts (50%, 75%, 90%, 100%)
- **Tagging Enforcement** — Required tags via Azure Policy
- **Cost Optimization** — Automated recommendations

### 7. Chaos Engineering

- **Azure Chaos Studio** — VM CPU stress, shutdown experiments
- **Resilience Validation** — Automated fault injection
- **Recovery Testing** — DR procedure validation

---

## Environment Configuration

| Parameter | Dev | Staging | Production |
|-----------|-----|---------|------------|
| Zone Redundancy | No | No | Yes |
| Private Endpoints | No | Yes | Yes |
| Log Retention | 30 days | 90 days | 365 days |
| Chaos Engineering | Yes | Yes | No |
| AIOps | Yes | Yes | Yes |
| Sentinel | No | No | Yes |
| Daily Quota | 10 GB | 50 GB | 100 GB |

---

## CI/CD Pipelines

### Infrastructure Pipeline

Triggered on changes to `infra/` directory:

1. **Validate** — Bicep lint and build
2. **Security Scan** — Checkov and Microsoft Security DevOps
3. **What-If** — Preview deployment changes
4. **Deploy Dev** — Automatic on main branch
5. **Deploy Staging** — Manual approval
6. **Deploy Production** — Manual approval with environment protection

### Function App Pipeline

Triggered on changes to `src/functions/`:

1. **Build** — Package Python functions
2. **Test** — Unit and integration tests
3. **Deploy Dev** — Automatic
4. **Deploy Staging** — With smoke tests
5. **Deploy Production** — Blue-green with slot swap

---

## Monitoring Dashboard Audience Model

| Audience | View | Questions Answered |
|----------|------|-------------------|
| **Executive** | Ops Summary | Are we healthy? SLA? Incident count? |
| **Operations** | VM Health Grid | Which VMs need attention? Trend? Action? |
| **Security** | Sentinel Overview | Threats? Compliance? Vulnerabilities? |
| **FinOps** | Cost Dashboard | Spend vs budget? Optimization opportunities? |

---

## Contributing

1. Create a feature branch from `main`
2. Make changes following the existing patterns
3. Run validation: `./scripts/deployment/validate-and-deploy.sh -e dev -a validate`
4. Submit PR with infrastructure what-if output
5. Wait for CI checks and approval

---

## License

MIT License — See [LICENSE](LICENSE) for details.

---

## Contact

**Dr. Tatianna Gilliam**  
Cloud & AI Architect | AZ-305 | AI-102 | AZ-104  
Platform Engineering Lead
