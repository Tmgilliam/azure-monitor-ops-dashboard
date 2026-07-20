#!/usr/bin/env bash
# =============================================================================
# Azure Operations Platform - Deployment Script
# =============================================================================
# Validates and deploys infrastructure with proper checks and safeguards
# =============================================================================

set -euo pipefail

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

# Script configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
BICEP_DIR="${PROJECT_ROOT}/infra/bicep"

# Default values
ENVIRONMENT="${ENVIRONMENT:-dev}"
LOCATION="${LOCATION:-eastus}"
ACTION="${ACTION:-what-if}"
DRY_RUN="${DRY_RUN:-false}"

# Logging functions
log_info() { echo -e "${BLUE}[INFO]${NC} $*"; }
log_success() { echo -e "${GREEN}[SUCCESS]${NC} $*"; }
log_warn() { echo -e "${YELLOW}[WARN]${NC} $*"; }
log_error() { echo -e "${RED}[ERROR]${NC} $*" >&2; }

usage() {
    cat << EOF
Usage: $(basename "$0") [OPTIONS]

Azure Operations Platform Deployment Script

Options:
    -e, --environment   Target environment (dev|staging|prod) [default: dev]
    -l, --location      Azure region [default: eastus]
    -a, --action        Action to perform (validate|what-if|deploy|destroy) [default: what-if]
    -d, --dry-run       Show commands without executing [default: false]
    -h, --help          Show this help message

Examples:
    $(basename "$0") -e dev -a validate
    $(basename "$0") -e staging -a what-if
    $(basename "$0") -e prod -a deploy

EOF
    exit 0
}

parse_args() {
    while [[ $# -gt 0 ]]; do
        case $1 in
            -e|--environment) ENVIRONMENT="$2"; shift 2 ;;
            -l|--location) LOCATION="$2"; shift 2 ;;
            -a|--action) ACTION="$2"; shift 2 ;;
            -d|--dry-run) DRY_RUN="true"; shift ;;
            -h|--help) usage ;;
            *) log_error "Unknown option: $1"; usage ;;
        esac
    done

    if [[ ! "$ENVIRONMENT" =~ ^(dev|staging|prod)$ ]]; then
        log_error "Invalid environment: $ENVIRONMENT"
        exit 1
    fi

    if [[ ! "$ACTION" =~ ^(validate|what-if|deploy|destroy)$ ]]; then
        log_error "Invalid action: $ACTION"
        exit 1
    fi
}

check_prerequisites() {
    log_info "Checking prerequisites..."
    
    local missing_tools=()
    
    command -v az &>/dev/null || missing_tools+=("az")
    command -v jq &>/dev/null || missing_tools+=("jq")
    
    if [[ ${#missing_tools[@]} -gt 0 ]]; then
        log_error "Missing required tools: ${missing_tools[*]}"
        exit 1
    fi

    if ! az account show &>/dev/null; then
        log_error "Not logged in to Azure. Run 'az login' first."
        exit 1
    fi

    if ! az bicep version &>/dev/null; then
        log_warn "Bicep CLI not installed. Installing..."
        az bicep install
    fi

    log_success "Prerequisites check passed"
}

validate_bicep() {
    log_info "Validating Bicep templates..."
    
    if ! az bicep build --file "${BICEP_DIR}/main.bicep" --outdir /tmp/bicep-validate; then
        log_error "Bicep validation failed"
        exit 1
    fi

    log_info "Running Bicep linter..."
    az bicep lint --file "${BICEP_DIR}/main.bicep" || true

    log_success "Bicep validation passed"
}

run_security_scan() {
    log_info "Running security scan..."
    
    if command -v checkov &>/dev/null; then
        checkov --directory "${BICEP_DIR}" --framework bicep --soft-fail || true
    else
        log_warn "Checkov not installed, skipping security scan"
    fi
}

run_policy_check() {
    log_info "Running OPA policy check..."
    
    if command -v opa &>/dev/null; then
        az bicep build --file "${BICEP_DIR}/main.bicep" --outfile /tmp/main.json
        opa eval \
            --input /tmp/main.json \
            --data "${PROJECT_ROOT}/policies/opa/monitoring-compliance.rego" \
            "data.azure.monitoring.deny" || true
    else
        log_warn "OPA not installed, skipping policy check"
    fi
}

perform_what_if() {
    log_info "Running what-if analysis for ${ENVIRONMENT}..."
    
    local param_file="${BICEP_DIR}/environments/${ENVIRONMENT}/main.bicepparam"
    
    if [[ ! -f "$param_file" ]]; then
        log_error "Parameter file not found: $param_file"
        exit 1
    fi

    local cmd="az deployment sub what-if \
        --location ${LOCATION} \
        --template-file ${BICEP_DIR}/main.bicep \
        --parameters ${param_file}"

    if [[ "$DRY_RUN" == "true" ]]; then
        echo "$cmd"
    else
        eval "$cmd"
    fi
}

deploy_infrastructure() {
    log_info "Deploying infrastructure to ${ENVIRONMENT}..."
    
    if [[ "$ENVIRONMENT" == "prod" ]]; then
        log_warn "Production deployment requires manual confirmation"
        read -rp "Type 'DEPLOY-PROD' to continue: " confirm
        if [[ "$confirm" != "DEPLOY-PROD" ]]; then
            log_error "Deployment cancelled"
            exit 1
        fi
    fi

    local param_file="${BICEP_DIR}/environments/${ENVIRONMENT}/main.bicepparam"
    local deployment_name="deploy-ops-platform-${ENVIRONMENT}-$(date +%Y%m%d%H%M%S)"

    local cmd="az deployment sub create \
        --name ${deployment_name} \
        --location ${LOCATION} \
        --template-file ${BICEP_DIR}/main.bicep \
        --parameters ${param_file}"

    if [[ "$DRY_RUN" == "true" ]]; then
        echo "$cmd"
    else
        eval "$cmd"
        
        log_info "Deployment completed. Fetching outputs..."
        az deployment sub show \
            --name "${deployment_name}" \
            --query "properties.outputs" \
            -o json | jq .
    fi

    log_success "Deployment to ${ENVIRONMENT} completed successfully"
}

post_deployment_validation() {
    log_info "Running post-deployment validation..."
    
    local rg_name="rg-ops-platform-${ENVIRONMENT}-monitoring-${LOCATION}"
    local workspace_name="law-ops-platform-${ENVIRONMENT}-${LOCATION}"
    
    if az monitor log-analytics workspace show \
        --resource-group "$rg_name" \
        --workspace-name "$workspace_name" &>/dev/null; then
        log_success "Log Analytics workspace verified"
    else
        log_warn "Could not verify Log Analytics workspace"
    fi
}

main() {
    parse_args "$@"
    
    log_info "Azure Operations Platform Deployment"
    log_info "Environment: ${ENVIRONMENT}"
    log_info "Location: ${LOCATION}"
    log_info "Action: ${ACTION}"
    echo ""

    check_prerequisites

    case "$ACTION" in
        validate)
            validate_bicep
            run_security_scan
            run_policy_check
            ;;
        what-if)
            validate_bicep
            perform_what_if
            ;;
        deploy)
            validate_bicep
            run_security_scan
            perform_what_if
            deploy_infrastructure
            post_deployment_validation
            ;;
        destroy)
            log_error "Destroy action not implemented for safety"
            exit 1
            ;;
    esac

    log_success "Operation completed successfully"
}

main "$@"
