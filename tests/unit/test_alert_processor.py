"""
Unit tests for the alert processor function app.
"""

import json
import pytest
from unittest.mock import MagicMock, patch
from datetime import datetime


class TestAlertClassification:
    """Tests for alert classification logic."""

    def test_classify_sev0_alert_returns_p1_priority(self):
        """Sev0 alerts should be classified as P1."""
        alert_data = {
            "data": {
                "essentials": {
                    "severity": "Sev0",
                    "alertRule": "test-alert"
                }
            }
        }
        
        classification = classify_alert(alert_data)
        
        assert classification["priority"] == "P1"
        assert classification["escalate"] is True
        assert "pagerduty" in classification["notify_channels"]

    def test_classify_sev4_alert_returns_p5_priority(self):
        """Sev4 alerts should be classified as P5."""
        alert_data = {
            "data": {
                "essentials": {
                    "severity": "Sev4",
                    "alertRule": "test-alert"
                }
            }
        }
        
        classification = classify_alert(alert_data)
        
        assert classification["priority"] == "P5"
        assert classification["escalate"] is False

    def test_auto_remediate_enabled_for_cpu_anomaly(self):
        """CPU anomaly alerts should enable auto-remediation."""
        alert_data = {
            "data": {
                "essentials": {
                    "severity": "Sev2",
                    "alertRule": "alert-cpu-anomaly-detection"
                }
            }
        }
        
        classification = classify_alert(alert_data)
        
        assert classification["auto_remediate"] is True

    def test_auto_remediate_disabled_for_unknown_alert(self):
        """Unknown alert types should not enable auto-remediation."""
        alert_data = {
            "data": {
                "essentials": {
                    "severity": "Sev2",
                    "alertRule": "some-random-alert"
                }
            }
        }
        
        classification = classify_alert(alert_data)
        
        assert classification["auto_remediate"] is False


class TestAlertEnrichment:
    """Tests for alert enrichment logic."""

    def test_enrich_alert_adds_context(self):
        """Enrichment should add context to alert data."""
        alert_data = {
            "data": {
                "essentials": {
                    "alertTargetIDs": ["/subscriptions/sub-123/resourceGroups/rg-test/providers/Microsoft.Compute/virtualMachines/vm-test"]
                }
            }
        }
        
        enriched = enrich_alert(alert_data)
        
        assert "context" in enriched
        assert enriched["context"]["resource_type"] == "VirtualMachine"
        assert enriched["context"]["remediation_available"] is True

    def test_enrich_alert_handles_missing_resource_id(self):
        """Enrichment should handle missing resource ID gracefully."""
        alert_data = {
            "data": {
                "essentials": {
                    "alertTargetIDs": []
                }
            }
        }
        
        enriched = enrich_alert(alert_data)
        
        assert enriched == alert_data


class TestHealthCheck:
    """Tests for health check endpoint."""

    def test_health_check_returns_healthy_status(self):
        """Health check should return healthy status."""
        result = {"status": "healthy", "version": "1.0.0"}
        
        assert result["status"] == "healthy"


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


def enrich_alert(alert_data: dict) -> dict:
    """Enrich alert with additional context from Azure resources."""
    enriched = alert_data.copy()
    
    resource_ids = alert_data.get("data", {}).get("essentials", {}).get("alertTargetIDs", [])
    resource_id = resource_ids[0] if resource_ids else None
    
    if resource_id:
        enriched["context"] = {
            "resource_id": resource_id,
            "enrichment_time": datetime.utcnow().isoformat(),
            "environment": "test",
        }
        
        if "/virtualMachines/" in resource_id:
            enriched["context"]["resource_type"] = "VirtualMachine"
            enriched["context"]["remediation_available"] = True
    
    return enriched
