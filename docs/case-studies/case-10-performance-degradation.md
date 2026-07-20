# Case Study 10: Performance Degradation Prevention

## Executive Summary

| Attribute | Value |
|-----------|-------|
| **Industry** | Media & Entertainment |
| **Scale** | 2,000 VMs, 50M daily users |
| **Business Impact** | 23% user drop-off during peak event |
| **Root Cause** | No baseline comparison for performance metrics |
| **Solution** | AIOps anomaly detection + auto-scaling triggers |
| **Implementation Time** | 3-5 days |

---

## Problem Statement

During a major live streaming event, application response times increased from 200ms to 3 seconds. Users began dropping off. The monitoring team didn't notice because there were no baseline comparisons - they were watching absolute thresholds that hadn't been breached.

### Symptoms
- Response times increased 15x (200ms → 3s)
- 23% user drop-off during peak
- Static alert thresholds not triggered
- No baseline/anomaly detection
- Manual scaling too slow

### Business Impact
- 23% audience loss during premium event
- $2.8M estimated revenue impact
- Brand reputation damage
- Sponsor concerns
- Post-event engineering review

---

## Solution Architecture

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                    PERFORMANCE DEGRADATION PREVENTION                        │
├─────────────────────────────────────────────────────────────────────────────┤
│                                                                              │
│  ┌─────────────────────────────────────────────────────────────────────┐   │
│  │                    TELEMETRY COLLECTION                              │   │
│  │  ┌─────────────┐    ┌─────────────┐    ┌─────────────┐             │   │
│  │  │ App         │    │ Custom      │    │ Distributed │             │   │
│  │  │ Insights    │    │ Metrics     │    │ Tracing     │             │   │
│  │  │ (APM)       │    │ (Business)  │    │ (E2E)       │             │   │
│  │  └─────────────┘    └─────────────┘    └─────────────┘             │   │
│  └─────────────────────────────────────────────────────────────────────┘   │
│                                    │                                        │
│                                    ▼                                        │
│  ┌─────────────────────────────────────────────────────────────────────┐   │
│  │                    AIOPS ANOMALY DETECTION                           │   │
│  │                                                                      │   │
│  │  ┌─────────────────────────────────────────────────────────────┐   │   │
│  │  │              BASELINE LEARNING                               │   │   │
│  │  │  • Hourly patterns (day/night)                              │   │   │
│  │  │  • Daily patterns (weekday/weekend)                         │   │   │
│  │  │  • Seasonal patterns (events/holidays)                      │   │   │
│  │  │  • Per-endpoint baselines                                   │   │   │
│  │  └─────────────────────────────────────────────────────────────┘   │   │
│  │                              │                                       │   │
│  │                              ▼                                       │   │
│  │  ┌─────────────────────────────────────────────────────────────┐   │   │
│  │  │              ANOMALY MODELS                                  │   │   │
│  │  │  • Statistical (Z-Score, IQR)                               │   │   │
│  │  │  • ML (Isolation Forest)                                    │   │   │
│  │  │  • Time-Series (Prophet, ARIMA)                             │   │   │
│  │  │  • Smart Detection (App Insights)                           │   │   │
│  │  └─────────────────────────────────────────────────────────────┘   │   │
│  └─────────────────────────────────────────────────────────────────────┘   │
│                                    │                                        │
│                    ┌───────────────┼───────────────┐                       │
│                    ▼               ▼               ▼                       │
│             ┌───────────┐   ┌───────────┐   ┌───────────┐                 │
│             │ Anomaly   │   │ Trend     │   │ Forecast  │                 │
│             │ Alert     │   │ Alert     │   │ Alert     │                 │
│             │ (sudden)  │   │ (gradual) │   │ (predict) │                 │
│             └─────┬─────┘   └─────┬─────┘   └─────┬─────┘                 │
│                   │               │               │                        │
│                   └───────────────┼───────────────┘                       │
│                                   ▼                                        │
│  ┌─────────────────────────────────────────────────────────────────────┐   │
│  │                    AUTO-REMEDIATION                                  │   │
│  │  ┌─────────────┐    ┌─────────────┐    ┌─────────────┐             │   │
│  │  │ Auto-Scale  │    │ CDN         │    │ Circuit     │             │   │
│  │  │ Trigger     │    │ Purge/Warm  │    │ Breaker     │             │   │
│  │  └─────────────┘    └─────────────┘    └─────────────┘             │   │
│  └─────────────────────────────────────────────────────────────────────┘   │
│                                                                              │
└─────────────────────────────────────────────────────────────────────────────┘
```

---

## Implementation Guide

### Phase 1: Enhanced APM Configuration (Day 1)

#### Step 1.1: Application Insights with Smart Detection

```bicep
// infra/bicep/modules/monitoring/application-insights-apm.bicep

@description('Environment')
param environment string

@description('Naming prefix')
param namingPrefix string

@description('Location')
param location string

@description('Log Analytics Workspace ID')
param logAnalyticsWorkspaceId string

@description('Tags')
param tags object

var appInsightsName = 'appi-${namingPrefix}-${environment}-${location}'

// Application Insights with enhanced configuration
resource appInsights 'Microsoft.Insights/components@2020-02-02' = {
  name: appInsightsName
  location: location
  tags: tags
  kind: 'web'
  properties: {
    Application_Type: 'web'
    WorkspaceResourceId: logAnalyticsWorkspaceId
    IngestionMode: 'LogAnalytics'
    DisableLocalAuth: true
    publicNetworkAccessForIngestion: 'Enabled'
    publicNetworkAccessForQuery: 'Enabled'
    RetentionInDays: 90
    SamplingPercentage: environment == 'prod' ? 100 : 50
    DisableIpMasking: false
  }
}

// Smart Detection Rules
resource smartDetectionResponseTime 'Microsoft.Insights/components/ProactiveDetectionConfigs@2018-05-01-preview' = {
  parent: appInsights
  name: 'slowpageloadtime'
  properties: {
    RuleDefinitions: {
      Name: 'slowpageloadtime'
      DisplayName: 'Slow page load time'
      Description: 'Smart Detection rules notify you of performance anomaly issues.'
      HelpUrl: 'https://docs.microsoft.com/en-us/azure/application-insights/app-insights-proactive-performance-diagnostics'
      IsHidden: false
      IsEnabledByDefault: true
      IsInPreview: false
      SupportsEmailNotifications: true
    }
    Enabled: true
    SendEmailsToSubscriptionOwners: true
    CustomEmails: ['ops-team@example.com']
  }
}

resource smartDetectionServerResponse 'Microsoft.Insights/components/ProactiveDetectionConfigs@2018-05-01-preview' = {
  parent: appInsights
  name: 'slowserverresponsetime'
  properties: {
    RuleDefinitions: {
      Name: 'slowserverresponsetime'
      DisplayName: 'Slow server response time'
      Description: 'Smart Detection rules notify you of performance anomaly issues.'
      HelpUrl: 'https://docs.microsoft.com/en-us/azure/application-insights/app-insights-proactive-performance-diagnostics'
      IsHidden: false
      IsEnabledByDefault: true
      IsInPreview: false
      SupportsEmailNotifications: true
    }
    Enabled: true
    SendEmailsToSubscriptionOwners: true
    CustomEmails: ['ops-team@example.com']
  }
}

resource smartDetectionDegradation 'Microsoft.Insights/components/ProactiveDetectionConfigs@2018-05-01-preview' = {
  parent: appInsights
  name: 'degradationindependencyduration'
  properties: {
    RuleDefinitions: {
      Name: 'degradationindependencyduration'
      DisplayName: 'Degradation in dependency duration'
      Description: 'Smart Detection rules notify you of performance anomaly issues.'
      HelpUrl: 'https://docs.microsoft.com/en-us/azure/application-insights/app-insights-proactive-performance-diagnostics'
      IsHidden: false
      IsEnabledByDefault: true
      IsInPreview: false
      SupportsEmailNotifications: true
    }
    Enabled: true
    SendEmailsToSubscriptionOwners: true
    CustomEmails: ['ops-team@example.com']
  }
}

output appInsightsId string = appInsights.id
output appInsightsInstrumentationKey string = appInsights.properties.InstrumentationKey
output appInsightsConnectionString string = appInsights.properties.ConnectionString
```

### Phase 2: AIOps Anomaly Detection (Day 1-2)

#### Step 2.1: Response Time Anomaly Detection

```bicep
// Anomaly detection alert rules using Log Analytics

resource responseTimeAnomalyAlert 'Microsoft.Insights/scheduledQueryRules@2023-03-15-preview' = {
  name: 'alert-${namingPrefix}-response-time-anomaly'
  location: location
  tags: union(tags, { alertType: 'anomaly-detection', metric: 'response-time' })
  properties: {
    displayName: 'Response Time Anomaly Detected'
    description: 'Response time has deviated significantly from baseline'
    severity: 1
    enabled: true
    evaluationFrequency: 'PT5M'
    scopes: [logAnalyticsWorkspace.id]
    windowSize: 'PT15M'
    criteria: {
      allOf: [
        {
          query: '''
            // Calculate dynamic baseline from past 7 days same hour
            let BaselineData = AppRequests
            | where TimeGenerated between (ago(7d) .. ago(1h))
            | extend HourOfDay = hourofday(TimeGenerated), DayOfWeek = dayofweek(TimeGenerated)
            | summarize 
                AvgDuration = avg(DurationMs),
                StdDev = stdev(DurationMs),
                P95Duration = percentile(DurationMs, 95)
              by HourOfDay, DayOfWeek;
            
            // Get current metrics
            let CurrentData = AppRequests
            | where TimeGenerated > ago(15m)
            | extend HourOfDay = hourofday(TimeGenerated), DayOfWeek = dayofweek(TimeGenerated)
            | summarize 
                CurrentAvg = avg(DurationMs),
                CurrentP95 = percentile(DurationMs, 95),
                RequestCount = count()
              by HourOfDay, DayOfWeek;
            
            // Compare current to baseline
            CurrentData
            | join kind=inner BaselineData on HourOfDay, DayOfWeek
            | extend 
                ZScore = (CurrentAvg - AvgDuration) / StdDev,
                PercentIncrease = ((CurrentAvg - AvgDuration) / AvgDuration) * 100
            | where ZScore > 3 or PercentIncrease > 100  // 3 sigma or 2x increase
            | project 
                TimeGenerated = now(),
                CurrentAvgMs = round(CurrentAvg, 2),
                BaselineAvgMs = round(AvgDuration, 2),
                ZScore = round(ZScore, 2),
                PercentIncrease = round(PercentIncrease, 1),
                RequestCount
          '''
          timeAggregation: 'Count'
          operator: 'GreaterThan'
          threshold: 0
          failingPeriods: {
            numberOfEvaluationPeriods: 2
            minFailingPeriodsToAlert: 2
          }
        }
      ]
    }
    autoMitigate: false
    actions: {
      actionGroups: [criticalActionGroup.id]
      customProperties: {
        alertCategory: 'performance'
        runbook: 'Invoke-PerformanceRemediation'
        autoRemediate: 'true'
      }
    }
  }
}
```

#### Step 2.2: Gradual Degradation Detection

```kql
// kql/gradual-degradation-detection.kql

// Detect gradual performance degradation over hours
let LookbackHours = 6;
let WindowMinutes = 30;

AppRequests
| where TimeGenerated > ago(LookbackHours * 1h)
| summarize 
    AvgDuration = avg(DurationMs),
    P95Duration = percentile(DurationMs, 95),
    ErrorRate = countif(Success == false) * 100.0 / count()
  by bin(TimeGenerated, WindowMinutes * 1m)
| order by TimeGenerated asc
| serialize 
| extend 
    PrevAvg = prev(AvgDuration, 1),
    PrevP95 = prev(P95Duration, 1),
    WindowNum = row_number()
| where isnotnull(PrevAvg)
| extend 
    AvgChange = (AvgDuration - PrevAvg) / PrevAvg * 100,
    P95Change = (P95Duration - PrevP95) / PrevP95 * 100
| summarize 
    TotalAvgIncrease = sum(iff(AvgChange > 0, AvgChange, 0.0)),
    ConsecutiveIncreases = countif(AvgChange > 5),  // > 5% increase
    CurrentAvg = max(AvgDuration),
    StartAvg = min(AvgDuration)
| extend 
    TotalDegradation = (CurrentAvg - StartAvg) / StartAvg * 100
| where TotalDegradation > 50 and ConsecutiveIncreases >= 3
| project 
    AlertType = "Gradual Degradation",
    StartResponseTime = round(StartAvg, 2),
    CurrentResponseTime = round(CurrentAvg, 2),
    TotalDegradationPercent = round(TotalDegradation, 1),
    ConsecutiveWindowsIncreasing = ConsecutiveIncreases
```

### Phase 3: Predictive Alerting (Day 2-3)

#### Step 3.1: Capacity Forecast Alert

```python
# src/functions/capacity-forecaster/function_app.py

import azure.functions as func
from azure.identity import DefaultAzureCredential
from azure.monitor.query import LogsQueryClient
from datetime import datetime, timedelta
import pandas as pd
from prophet import Prophet
import json
import os
import logging

app = func.FunctionApp()

WORKSPACE_ID = os.environ.get("LOG_ANALYTICS_WORKSPACE_ID")


@app.function_name(name="CapacityForecast")
@app.timer_trigger(schedule="0 0 */6 * * *", arg_name="timer")  # Every 6 hours
async def capacity_forecast(timer: func.TimerRequest) -> None:
    """
    Forecasts capacity needs and alerts on predicted resource exhaustion.
    Uses Prophet for time-series forecasting.
    """
    credential = DefaultAzureCredential()
    logs_client = LogsQueryClient(credential)
    
    metrics_to_forecast = [
        {"name": "RequestRate", "query": get_request_rate_query()},
        {"name": "ResponseTime", "query": get_response_time_query()},
        {"name": "ErrorRate", "query": get_error_rate_query()}
    ]
    
    forecasts = {}
    
    for metric in metrics_to_forecast:
        try:
            # Get historical data
            result = logs_client.query_workspace(
                WORKSPACE_ID, 
                metric["query"],
                timespan=timedelta(days=14)
            )
            
            if result.tables and result.tables[0].rows:
                df = pd.DataFrame(
                    result.tables[0].rows,
                    columns=['ds', 'y']
                )
                df['ds'] = pd.to_datetime(df['ds'])
                
                # Train Prophet model
                model = Prophet(
                    changepoint_prior_scale=0.05,
                    seasonality_mode='multiplicative',
                    daily_seasonality=True,
                    weekly_seasonality=True
                )
                model.fit(df)
                
                # Forecast next 24 hours
                future = model.make_future_dataframe(periods=24, freq='H')
                forecast = model.predict(future)
                
                # Get forecast for next 24h
                forecast_next_24h = forecast[forecast['ds'] > datetime.utcnow()]
                
                forecasts[metric["name"]] = {
                    "current": float(df['y'].iloc[-1]),
                    "forecast_max_24h": float(forecast_next_24h['yhat_upper'].max()),
                    "forecast_avg_24h": float(forecast_next_24h['yhat'].mean()),
                    "trend": "increasing" if forecast_next_24h['yhat'].iloc[-1] > df['y'].iloc[-1] else "stable"
                }
                
        except Exception as e:
            logging.error(f"Forecast failed for {metric['name']}: {e}")
    
    # Check for concerning forecasts
    alerts = []
    
    if forecasts.get("ResponseTime", {}).get("forecast_max_24h", 0) > 1000:  # 1 second
        alerts.append({
            "metric": "ResponseTime",
            "severity": "Warning",
            "message": f"Response time predicted to reach {forecasts['ResponseTime']['forecast_max_24h']:.0f}ms in next 24h",
            "recommendation": "Consider pre-scaling or investigating slow dependencies"
        })
    
    if forecasts.get("ErrorRate", {}).get("forecast_max_24h", 0) > 5:  # 5%
        alerts.append({
            "metric": "ErrorRate",
            "severity": "Warning", 
            "message": f"Error rate predicted to reach {forecasts['ErrorRate']['forecast_max_24h']:.1f}% in next 24h",
            "recommendation": "Review error patterns and dependency health"
        })
    
    # Log forecast summary
    logging.info(f"Capacity Forecast: {json.dumps(forecasts)}")
    
    if alerts:
        await send_forecast_alerts(alerts)


def get_request_rate_query():
    return """
    AppRequests
    | where TimeGenerated > ago(14d)
    | summarize RequestCount = count() by bin(TimeGenerated, 1h)
    | project ds = TimeGenerated, y = toreal(RequestCount)
    | order by ds asc
    """


def get_response_time_query():
    return """
    AppRequests
    | where TimeGenerated > ago(14d)
    | summarize AvgDuration = avg(DurationMs) by bin(TimeGenerated, 1h)
    | project ds = TimeGenerated, y = AvgDuration
    | order by ds asc
    """


def get_error_rate_query():
    return """
    AppRequests
    | where TimeGenerated > ago(14d)
    | summarize 
        ErrorRate = countif(Success == false) * 100.0 / count()
      by bin(TimeGenerated, 1h)
    | project ds = TimeGenerated, y = ErrorRate
    | order by ds asc
    """


async def send_forecast_alerts(alerts):
    """Send predictive alerts to operations team."""
    # Implementation: send to action group webhook
    pass
```

### Phase 4: Auto-Scaling Integration (Day 3-4)

#### Step 4.1: Performance-Based Auto-Scale

```bicep
// infra/bicep/modules/compute/performance-autoscale.bicep

@description('VMSS Resource ID')
param vmssResourceId string

@description('Naming prefix')
param namingPrefix string

@description('Tags')
param tags object

resource autoscaleSettings 'Microsoft.Insights/autoscalesettings@2022-10-01' = {
  name: 'autoscale-${namingPrefix}-performance'
  location: resourceGroup().location
  tags: tags
  properties: {
    name: 'autoscale-${namingPrefix}-performance'
    targetResourceUri: vmssResourceId
    enabled: true
    profiles: [
      {
        name: 'Performance-Based-Profile'
        capacity: {
          minimum: '2'
          maximum: '20'
          default: '3'
        }
        rules: [
          // Scale out on high CPU
          {
            metricTrigger: {
              metricName: 'Percentage CPU'
              metricResourceUri: vmssResourceId
              timeGrain: 'PT1M'
              statistic: 'Average'
              timeWindow: 'PT5M'
              timeAggregation: 'Average'
              operator: 'GreaterThan'
              threshold: 70
            }
            scaleAction: {
              direction: 'Increase'
              type: 'ChangeCount'
              value: '2'
              cooldown: 'PT5M'
            }
          }
          // Scale out on high request queue
          {
            metricTrigger: {
              metricName: 'ApproximateMessageCount'
              metricResourceUri: '/subscriptions/.../queues/requests'
              timeGrain: 'PT1M'
              statistic: 'Average'
              timeWindow: 'PT5M'
              timeAggregation: 'Average'
              operator: 'GreaterThan'
              threshold: 1000
            }
            scaleAction: {
              direction: 'Increase'
              type: 'ChangeCount'
              value: '3'
              cooldown: 'PT5M'
            }
          }
          // Scale in on low CPU
          {
            metricTrigger: {
              metricName: 'Percentage CPU'
              metricResourceUri: vmssResourceId
              timeGrain: 'PT1M'
              statistic: 'Average'
              timeWindow: 'PT10M'
              timeAggregation: 'Average'
              operator: 'LessThan'
              threshold: 30
            }
            scaleAction: {
              direction: 'Decrease'
              type: 'ChangeCount'
              value: '1'
              cooldown: 'PT10M'
            }
          }
        ]
      }
      // Event profile - higher capacity
      {
        name: 'Event-Profile'
        capacity: {
          minimum: '10'
          maximum: '50'
          default: '15'
        }
        rules: [
          {
            metricTrigger: {
              metricName: 'Percentage CPU'
              metricResourceUri: vmssResourceId
              timeGrain: 'PT1M'
              statistic: 'Average'
              timeWindow: 'PT3M'
              timeAggregation: 'Average'
              operator: 'GreaterThan'
              threshold: 60
            }
            scaleAction: {
              direction: 'Increase'
              type: 'ChangeCount'
              value: '5'
              cooldown: 'PT3M'
            }
          }
        ]
        recurrence: {
          frequency: 'Week'
          schedule: {
            timeZone: 'Pacific Standard Time'
            days: ['Saturday', 'Sunday']
            hours: [18]  // 6 PM for evening events
            minutes: [0]
          }
        }
      }
    ]
    notifications: [
      {
        operation: 'Scale'
        email: {
          sendToSubscriptionAdministrator: false
          sendToSubscriptionCoAdministrators: false
          customEmails: ['ops-team@example.com']
        }
        webhooks: [
          {
            serviceUri: 'https://your-function.azurewebsites.net/api/autoscale-webhook'
          }
        ]
      }
    ]
    predictiveAutoscalePolicy: {
      scaleMode: 'Enabled'
      scaleLookAheadTime: 'PT10M'
    }
  }
}
```

### Phase 5: Real-Time Performance Dashboard (Day 4-5)

#### Step 5.1: Grafana Performance Dashboard

```json
{
  "annotations": {
    "list": []
  },
  "editable": true,
  "fiscalYearStartMonth": 0,
  "graphTooltip": 0,
  "id": null,
  "links": [],
  "liveNow": true,
  "panels": [
    {
      "datasource": "Azure Monitor",
      "fieldConfig": {
        "defaults": {
          "color": {
            "mode": "thresholds"
          },
          "mappings": [],
          "thresholds": {
            "mode": "absolute",
            "steps": [
              {"color": "green", "value": null},
              {"color": "yellow", "value": 500},
              {"color": "red", "value": 1000}
            ]
          },
          "unit": "ms"
        }
      },
      "gridPos": {"h": 4, "w": 6, "x": 0, "y": 0},
      "id": 1,
      "options": {
        "colorMode": "value",
        "graphMode": "area",
        "justifyMode": "auto",
        "orientation": "auto",
        "reduceOptions": {
          "calcs": ["lastNotNull"],
          "fields": "",
          "values": false
        },
        "textMode": "auto"
      },
      "pluginVersion": "10.0.0",
      "targets": [
        {
          "azureMonitor": {
            "aggregation": "Average",
            "metricName": "requests/duration",
            "metricNamespace": "microsoft.insights/components"
          },
          "queryType": "Azure Monitor"
        }
      ],
      "title": "Current Response Time",
      "type": "stat"
    },
    {
      "datasource": "Azure Monitor",
      "fieldConfig": {
        "defaults": {
          "color": {
            "mode": "palette-classic"
          },
          "custom": {
            "axisCenteredZero": false,
            "axisColorMode": "text",
            "axisLabel": "",
            "axisPlacement": "auto",
            "barAlignment": 0,
            "drawStyle": "line",
            "fillOpacity": 10,
            "gradientMode": "none",
            "hideFrom": {
              "legend": false,
              "tooltip": false,
              "viz": false
            },
            "lineInterpolation": "smooth",
            "lineWidth": 2,
            "pointSize": 5,
            "scaleDistribution": {
              "type": "linear"
            },
            "showPoints": "never",
            "spanNulls": false,
            "stacking": {
              "group": "A",
              "mode": "none"
            },
            "thresholdsStyle": {
              "mode": "line+area"
            }
          },
          "mappings": [],
          "thresholds": {
            "mode": "absolute",
            "steps": [
              {"color": "transparent", "value": null},
              {"color": "red", "value": 1000}
            ]
          },
          "unit": "ms"
        }
      },
      "gridPos": {"h": 8, "w": 12, "x": 0, "y": 4},
      "id": 2,
      "options": {
        "legend": {
          "calcs": ["mean", "max"],
          "displayMode": "table",
          "placement": "bottom",
          "showLegend": true
        },
        "tooltip": {
          "mode": "multi",
          "sort": "none"
        }
      },
      "targets": [
        {
          "azureLogAnalytics": {
            "query": "AppRequests | where TimeGenerated > ago(1h) | summarize AvgDuration = avg(DurationMs), P95 = percentile(DurationMs, 95), P99 = percentile(DurationMs, 99) by bin(TimeGenerated, 1m) | project TimeGenerated, AvgDuration, P95, P99",
            "resultFormat": "time_series"
          },
          "queryType": "Azure Log Analytics"
        }
      ],
      "title": "Response Time Trend (Avg, P95, P99)",
      "type": "timeseries"
    },
    {
      "datasource": "Azure Monitor",
      "fieldConfig": {
        "defaults": {
          "color": {
            "mode": "thresholds"
          },
          "mappings": [],
          "thresholds": {
            "mode": "absolute",
            "steps": [
              {"color": "green", "value": null},
              {"color": "yellow", "value": 1},
              {"color": "red", "value": 5}
            ]
          },
          "unit": "percent"
        }
      },
      "gridPos": {"h": 4, "w": 6, "x": 6, "y": 0},
      "id": 3,
      "options": {
        "colorMode": "value",
        "graphMode": "area",
        "justifyMode": "auto",
        "orientation": "auto",
        "reduceOptions": {
          "calcs": ["lastNotNull"],
          "fields": "",
          "values": false
        },
        "textMode": "auto"
      },
      "targets": [
        {
          "azureLogAnalytics": {
            "query": "AppRequests | where TimeGenerated > ago(5m) | summarize ErrorRate = countif(Success == false) * 100.0 / count()",
            "resultFormat": "table"
          },
          "queryType": "Azure Log Analytics"
        }
      ],
      "title": "Current Error Rate",
      "type": "stat"
    },
    {
      "datasource": "Azure Monitor",
      "gridPos": {"h": 8, "w": 12, "x": 12, "y": 4},
      "id": 4,
      "options": {},
      "targets": [
        {
          "azureLogAnalytics": {
            "query": "AppRequests | where TimeGenerated > ago(1h) | summarize RequestCount = count() by bin(TimeGenerated, 1m) | project TimeGenerated, RequestCount",
            "resultFormat": "time_series"
          },
          "queryType": "Azure Log Analytics"
        }
      ],
      "title": "Request Rate (per minute)",
      "type": "timeseries"
    },
    {
      "datasource": "Azure Monitor",
      "gridPos": {"h": 8, "w": 24, "x": 0, "y": 12},
      "id": 5,
      "options": {},
      "targets": [
        {
          "azureLogAnalytics": {
            "query": "AppRequests | where TimeGenerated > ago(1h) | summarize AvgDuration = avg(DurationMs), ErrorRate = countif(Success == false) * 100.0 / count(), RequestCount = count() by Name | top 20 by RequestCount desc | project Endpoint = Name, AvgDuration = round(AvgDuration, 2), ErrorRate = round(ErrorRate, 2), RequestCount",
            "resultFormat": "table"
          },
          "queryType": "Azure Log Analytics"
        }
      ],
      "title": "Top Endpoints by Request Volume",
      "type": "table"
    }
  ],
  "refresh": "30s",
  "schemaVersion": 38,
  "style": "dark",
  "tags": ["performance", "apm"],
  "templating": {
    "list": []
  },
  "time": {
    "from": "now-1h",
    "to": "now"
  },
  "timepicker": {},
  "timezone": "browser",
  "title": "Application Performance Overview",
  "version": 1
}
```

---

## Validation & Testing

### Load Test Procedure

```yaml
# load-tests/performance-baseline.yaml

config:
  target: 'https://your-app.azurewebsites.net'
  phases:
    - duration: 300
      arrivalRate: 10
      name: "Warm up"
    - duration: 600
      arrivalRate: 50
      name: "Ramp up"
    - duration: 900
      arrivalRate: 100
      name: "Sustained load"
    - duration: 300
      arrivalRate: 200
      name: "Peak load"
    - duration: 300
      arrivalRate: 50
      name: "Cool down"

scenarios:
  - name: "API Requests"
    flow:
      - get:
          url: "/api/health"
      - think: 1
      - get:
          url: "/api/content/featured"
      - think: 2
      - post:
          url: "/api/stream/start"
          json:
            contentId: "{{ $randomString() }}"
```

### Success Criteria

| Metric | Target | Measurement |
|--------|--------|-------------|
| Anomaly Detection Time | < 5 minutes | Degradation start to alert |
| False Positive Rate | < 5% | False anomalies / total |
| Auto-Scale Trigger Time | < 3 minutes | Threshold breach to scale |
| Forecast Accuracy | > 80% | Predicted vs actual (MAPE) |

---

## Operational Procedures

### Pre-Event Checklist

```markdown
## Major Event Preparation Checklist

### T-24 Hours
- [ ] Review capacity forecast
- [ ] Pre-scale to event profile minimum
- [ ] Verify CDN warm cache
- [ ] Test all monitoring dashboards
- [ ] Brief on-call team

### T-4 Hours
- [ ] Verify all scaling triggers active
- [ ] Check current error rates baseline
- [ ] Confirm all regions healthy
- [ ] Test failover readiness

### T-1 Hour
- [ ] Enable event auto-scale profile
- [ ] Start continuous monitoring session
- [ ] Verify real-time dashboard access
- [ ] Confirm communication channels

### During Event
- [ ] Monitor response times vs baseline
- [ ] Watch for anomaly alerts
- [ ] Track auto-scale actions
- [ ] Document any incidents
```

### Performance Degradation Response Runbook

```markdown
## Performance Degradation Response

### Detection
Alert received: Response time anomaly detected

### Immediate Actions (First 5 minutes)
1. Open real-time dashboard
2. Identify affected endpoints
3. Check auto-scale status
4. Review recent deployments

### Triage (5-15 minutes)
1. Determine scope (global vs regional vs endpoint-specific)
2. Check dependency health (databases, external APIs)
3. Review error logs for patterns
4. Assess user impact

### Remediation
Based on root cause:

**High CPU/Memory:**
- Trigger manual scale-out
- Enable more aggressive auto-scale

**Database Slow:**
- Check connection pool exhaustion
- Review slow query log
- Consider read replica failover

**External Dependency:**
- Enable circuit breaker
- Activate fallback/cache
- Notify dependency owner

### Communication
- Update status page
- Notify stakeholders
- Document timeline
```
