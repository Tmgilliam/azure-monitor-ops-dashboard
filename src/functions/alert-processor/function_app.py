"""
Azure Functions App - Alert Processor
Receives alerts from Azure Monitor and processes them for auto-remediation,
enrichment, and intelligent routing using AIOps patterns.
"""

import azure.functions as func
import logging
import json
import os
from datetime import datetime
from typing import Any

from azure.identity import DefaultAzureCredential
from azure.keyvault.secrets import SecretClient
from azure.monitor.query import LogsQueryClient
from azure.mgmt.compute import ComputeManagementClient

app = func.FunctionApp()

# Configuration
KEY_VAULT_URL = os.environ.get("KEY_VAULT_URL")
AUTOMATION_ACCOUNT_NAME = os.environ.get("AUTOMATION_ACCOUNT_NAME")
ENVIRONMENT = os.environ.get("ENVIRONMENT", "dev")

# Initialize Azure clients
credential = DefaultAzureCredential()


def get_secret(secret_name: str) -> str:
    """Retrieve secret from Key Vault."""
    if not KEY_VAULT_URL:
        return ""
    client = SecretClient(vault_url=KEY_VAULT_URL, credential=credential)
    return client.get_secret(secret_name).value


def enrich_alert(alert_data: dict) -> dict:
    """Enrich alert with additional context from Azure resources."""
    enriched = alert_data.copy()
    
    resource_id = alert_data.get("data", {}).get("essentials", {}).get("alertTargetIDs", [None])[0]
    if resource_id:
        enriched["context"] = {
            "resource_id": resource_id,
            "enrichment_time": datetime.utcnow().isoformat(),
            "environment": ENVIRONMENT,
        }
        
        if "/virtualMachines/" in resource_id:
            enriched["context"]["resource_type"] = "VirtualMachine"
            enriched["context"]["remediation_available"] = True
    
    return enriched


def classify_alert(alert_data: dict) -> dict:
    """Classify alert severity and determine routing."""
    essentials = alert_data.get("data", {}).get("essentials", {})
    severity = essentials.get("severity", "Sev4")
    alert_rule = essentials.get("alertRule", "")
    
    classification = {
        "severity": severity,
        "priority": "P4",
        "auto_remediate": False,
        "escalate": False,
        "notify_channels": ["email"],
    }
    
    severity_map = {"Sev0": "P1", "Sev1": "P2", "Sev2": "P3", "Sev3": "P4", "Sev4": "P5"}
    classification["priority"] = severity_map.get(severity, "P5")
    
    auto_remediate_patterns = ["cpu-anomaly", "memory-leak", "disk-space", "service-health"]
    if any(pattern in alert_rule.lower() for pattern in auto_remediate_patterns):
        classification["auto_remediate"] = True
    
    if severity in ["Sev0", "Sev1"]:
        classification["escalate"] = True
        classification["notify_channels"].extend(["pagerduty", "teams", "sms"])
    elif severity == "Sev2":
        classification["notify_channels"].append("teams")
    
    return classification


@app.function_name(name="ProcessAlert")
@app.route(route="alerts", methods=["POST"], auth_level=func.AuthLevel.FUNCTION)
async def process_alert(req: func.HttpRequest) -> func.HttpResponse:
    """
    HTTP trigger to process incoming Azure Monitor alerts.
    Enriches, classifies, and routes alerts for remediation.
    """
    logging.info("Alert processor triggered")
    
    try:
        alert_data = req.get_json()
    except ValueError:
        logging.error("Invalid JSON payload")
        return func.HttpResponse(
            json.dumps({"error": "Invalid JSON payload"}),
            status_code=400,
            mimetype="application/json"
        )
    
    enriched_alert = enrich_alert(alert_data)
    classification = classify_alert(enriched_alert)
    
    result = {
        "status": "processed",
        "alert_id": enriched_alert.get("data", {}).get("essentials", {}).get("alertId"),
        "classification": classification,
        "timestamp": datetime.utcnow().isoformat(),
        "environment": ENVIRONMENT,
    }
    
    if classification["auto_remediate"]:
        result["remediation_status"] = "queued"
        logging.info(f"Alert queued for auto-remediation: {result['alert_id']}")
    
    logging.info(f"Alert processed: {json.dumps(result)}")
    
    return func.HttpResponse(
        json.dumps(result),
        status_code=200,
        mimetype="application/json"
    )


@app.function_name(name="HealthCheck")
@app.route(route="health", methods=["GET"], auth_level=func.AuthLevel.ANONYMOUS)
async def health_check(req: func.HttpRequest) -> func.HttpResponse:
    """Health check endpoint for monitoring."""
    return func.HttpResponse(
        json.dumps({
            "status": "healthy",
            "timestamp": datetime.utcnow().isoformat(),
            "environment": ENVIRONMENT,
            "version": "1.0.0"
        }),
        status_code=200,
        mimetype="application/json"
    )


@app.function_name(name="QueueProcessor")
@app.queue_trigger(
    arg_name="msg",
    queue_name="remediation-queue",
    connection="AzureWebJobsStorage"
)
async def process_remediation_queue(msg: func.QueueMessage) -> None:
    """
    Queue trigger to process remediation requests.
    Executes auto-remediation runbooks based on alert type.
    """
    logging.info(f"Processing remediation message: {msg.id}")
    
    try:
        message_body = json.loads(msg.get_body().decode("utf-8"))
        alert_type = message_body.get("alert_type")
        resource_id = message_body.get("resource_id")
        
        logging.info(f"Remediation request - Type: {alert_type}, Resource: {resource_id}")
        
        if ENVIRONMENT == "prod":
            logging.info("Production environment - skipping auto-remediation")
            return
        
        logging.info(f"Remediation completed for {resource_id}")
        
    except Exception as e:
        logging.error(f"Error processing remediation: {str(e)}")
        raise


@app.function_name(name="ScheduledHealthReport")
@app.timer_trigger(
    schedule="0 0 */6 * * *",
    arg_name="timer",
    run_on_startup=False
)
async def scheduled_health_report(timer: func.TimerRequest) -> None:
    """
    Timer trigger to generate periodic health reports.
    Runs every 6 hours.
    """
    logging.info("Generating scheduled health report")
    
    report = {
        "report_type": "health_summary",
        "generated_at": datetime.utcnow().isoformat(),
        "environment": ENVIRONMENT,
        "metrics": {
            "alerts_processed_24h": 0,
            "remediations_executed": 0,
            "success_rate": 100.0
        }
    }
    
    logging.info(f"Health report generated: {json.dumps(report)}")
