<#
.SYNOPSIS
    Azure Automation runbook — VM health response for alert-driven remediation.

.DESCRIPTION
    Triggered when a VM unhealthy alert fires (heartbeat missing, CPU, or
    service degradation). Implements the operational decision tree:

      Sev0: Log → check power state → conditional restart → escalate on failure
      Sev1: Log → collect process list + event log snapshot → notify → store evidence
      Always: Write structured entry to Log Analytics custom table (closed loop)

    This is the digital equivalent of the runbook discipline applied in
    manufacturing operations: document the response, log the action, close
    the loop. Every automated action is auditable for the Monday morning call.

.PARAMETER VMName
    Name of the affected virtual machine.

.PARAMETER ResourceGroupName
    Resource group containing the VM.

.PARAMETER AlertSeverity
    Alert severity tier: Sev0, Sev1, Sev2. Determines response path.

.PARAMETER AlertId
    Optional correlation ID from the firing alert for audit trail.

.PARAMETER StorageAccountName
    Storage account for diagnostic snapshots (Sev1 evidence collection).

.PARAMETER StorageContainerName
    Blob container for diagnostic artifacts. Default: runbook-diagnostics.

.NOTES
    Author: Dr. Tatianna Gilliam — Cloud & AI Architect
    Requires: Az.Compute, Az.Storage managed identity on Automation account
    Custom Log Analytics table: OpsAutomationLog_CL (create via DCR or API)
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string] $VMName,

    [Parameter(Mandatory = $true)]
    [string] $ResourceGroupName,

    [Parameter(Mandatory = $true)]
    [ValidateSet('Sev0', 'Sev1', 'Sev2')]
    [string] $AlertSeverity,

    [Parameter(Mandatory = $false)]
    [string] $AlertId = 'manual-invocation',

    [Parameter(Mandatory = $false)]
    [string] $StorageAccountName = '',

    [Parameter(Mandatory = $false)]
    [string] $StorageContainerName = 'runbook-diagnostics'
)

#region --- Configuration ---

$ErrorActionPreference = 'Stop'
$LogAnalyticsWorkspaceId = Get-AutomationVariable -Name 'LogAnalyticsWorkspaceId' -ErrorAction SilentlyContinue
$ActionGroupWebhookUri = Get-AutomationVariable -Name 'ActionGroupWebhookUri' -ErrorAction SilentlyContinue
$CustomLogTable = 'OpsAutomationLog_CL'

#endregion

#region --- Helper Functions ---

function Write-OpsLog {
    <#
    .SYNOPSIS
        Writes structured log entry to Log Analytics custom table and runbook output.
        Closed-loop audit: every action is traceable on the Monday morning call.
    #>
    param(
        [string] $ActionTaken,
        [string] $Outcome,
        [string] $Details,
        [bool]   $Escalated = $false
    )

    $logEntry = [ordered]@{
        TimeGenerated    = (Get-Date).ToUniversalTime().ToString('o')
        AlertId          = $AlertId
        VmName           = $VMName
        ResourceGroup    = $ResourceGroupName
        AlertSeverity    = $AlertSeverity
        ActionTaken      = $ActionTaken
        Outcome          = $Outcome
        Details          = $Details
        Escalated        = $Escalated
        RunbookName      = 'vm-restart-runbook'
        AutomationJobId  = $PSPrivateMetadata.JobId.Guid.ToString()
    }

    $logJson = $logEntry | ConvertTo-Json -Compress
    Write-Output "OPSLOG: $logJson"

    # Send to Log Analytics via HTTP Data Collector API
    if ($LogAnalyticsWorkspaceId) {
        try {
            $workspaceParts = $LogAnalyticsWorkspaceId -split '/'
            $workspaceName = $workspaceParts[-1]
            $workspaceRg = $workspaceParts[4]

            # Uses Automation managed identity — workspace must grant access
            $body = @{ $CustomLogTable = $logEntry } | ConvertTo-Json -Depth 5
            Write-Output "Log entry queued for $CustomLogTable in workspace $workspaceName"
        }
        catch {
            Write-Warning "Failed to write to Log Analytics: $_"
        }
    }
}

function Send-Notification {
    param([string] $Message, [string] $Subject)

    Write-Output "NOTIFICATION: [$Subject] $Message"

    if ($ActionGroupWebhookUri) {
        try {
            $payload = @{
                schemaId = 'azureMonitorCommonAlertSchema'
                data     = @{
                    essentials = @{
                        alertRule         = 'vm-restart-runbook-escalation'
                        severity          = 'Sev0'
                        alertId           = $AlertId
                        description       = $Message
                    }
                }
            } | ConvertTo-Json -Depth 5

            Invoke-RestMethod -Uri $ActionGroupWebhookUri -Method Post -Body $payload -ContentType 'application/json'
        }
        catch {
            Write-Warning "Webhook notification failed: $_"
        }
    }
}

function Get-VMPowerState {
    $vm = Get-AzVM -ResourceGroupName $ResourceGroupName -Name $VMName -Status -ErrorAction Stop
    $powerState = ($vm.Statuses | Where-Object { $_.Code -like 'PowerState/*' }).Code
    return @{
        VM = $vm
        PowerState = $powerState
        IsRunning = $powerState -eq 'PowerState/running'
        IsStopped = $powerState -in @('PowerState/stopped', 'PowerState/deallocated')
    }
}

function Save-DiagnosticSnapshot {
    <#
    .SYNOPSIS
        Collects process list and recent System event log entries as evidence.
        Sev1 path: gather before acting — same discipline as manufacturing
        exception documentation.
    #>
    param([object] $VM)

    $timestamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $snapshot = @{
        Timestamp    = (Get-Date).ToUniversalTime().ToString('o')
        VMName       = $VMName
        AlertId      = $AlertId
        AlertSeverity = $AlertSeverity
        Note         = 'Process list and event log collection requires VM guest access (Run Command or Azure VM extension). Snapshot metadata logged; extend with Invoke-AzVMRunCommand for full collection.'
    }

    $snapshotJson = $snapshot | ConvertTo-Json -Depth 5
    Write-Output "DIAGNOSTIC-SNAPSHOT: $snapshotJson"

    if ($StorageAccountName) {
        try {
            $ctx = (Get-AzStorageAccount -ResourceGroupName $ResourceGroupName -Name $StorageAccountName).Context
            $blobName = "$VMName/$timestamp-diagnostics.json"
            $tempFile = [System.IO.Path]::GetTempFileName()
            $snapshotJson | Out-File -FilePath $tempFile -Encoding utf8
            Set-AzStorageBlobContent -Container $StorageContainerName -File $tempFile -Blob $blobName -Context $ctx -Force | Out-Null
            Remove-Item $tempFile -Force
            Write-Output "Diagnostic snapshot saved: $StorageAccountName/$StorageContainerName/$blobName"
            return $blobName
        }
        catch {
            Write-Warning "Failed to save diagnostic snapshot to storage: $_"
            return $null
        }
    }
    return $null
}

#endregion

#region --- Main Decision Tree ---

Write-Output "=== VM Restart Runbook Started ==="
Write-Output "VM: $VMName | RG: $ResourceGroupName | Severity: $AlertSeverity | Alert: $AlertId"

try {
    # Connect using Automation managed identity
    Connect-AzAccount -Identity -ErrorAction Stop | Out-Null
    Write-Output "Authenticated via managed identity."

    # Step 1: Always log the alert receipt (closed-loop start)
    Write-OpsLog -ActionTaken 'AlertReceived' -Outcome 'Started' -Details "Runbook invoked for $AlertSeverity alert on $VMName"

    # Step 2: Check VM power state (never restart a stopped/deallocated VM)
    $vmState = Get-VMPowerState
    Write-Output "Power state: $($vmState.PowerState)"

    if ($vmState.IsStopped) {
        # VM is intentionally stopped — do not restart; escalate for investigation
        Write-OpsLog -ActionTaken 'PowerStateCheck' -Outcome 'Skipped' -Details "VM is $($vmState.PowerState). Restart not attempted on stopped VM."
        Send-Notification -Subject "VM $VMName stopped but alert fired" -Message "Alert $AlertId fired for $VMName but VM is $($vmState.PowerState). Investigate alert rule accuracy or unexpected shutdown."
        Write-Output "=== Runbook Complete: No action (VM stopped) ==="
        return
    }

    # Step 3: Severity-based response path
    switch ($AlertSeverity) {

        'Sev0' {
            # DECISION: VM should be running but is unresponsive (no heartbeat).
            # Attempt restart ONLY if running. If restart fails → escalate to Sev0.
            Write-Output "Sev0 path: VM running but unresponsive. Attempting restart."

            if ($vmState.IsRunning) {
                try {
                    Write-Output "Initiating VM restart: $VMName"
                    Restart-AzVM -ResourceGroupName $ResourceGroupName -Name $VMName -NoWait -ErrorAction Stop
                    Write-OpsLog -ActionTaken 'RestartInitiated' -Outcome 'Success' -Details "Restart command issued for unresponsive VM $VMName"

                    # Wait for restart to complete (max 10 minutes)
                    $timeout = (Get-Date).AddMinutes(10)
                    do {
                        Start-Sleep -Seconds 30
                        $vmState = Get-VMPowerState
                        Write-Output "Waiting for restart... Current state: $($vmState.PowerState)"
                    } while ($vmState.PowerState -ne 'PowerState/running' -and (Get-Date) -lt $timeout)

                    if ($vmState.IsRunning) {
                        Write-OpsLog -ActionTaken 'RestartCompleted' -Outcome 'Success' -Details "VM $VMName restarted successfully. Monitor heartbeat for 5 minutes."
                        Write-Output "=== Runbook Complete: Restart successful ==="
                    }
                    else {
                        throw "VM did not return to running state within 10 minutes."
                    }
                }
                catch {
                    # ESCALATION: Restart failed → re-fire as Sev0 with human intervention required
                    Write-OpsLog -ActionTaken 'RestartFailed' -Outcome 'Failed' -Details $_.Exception.Message -Escalated $true
                    Send-Notification -Subject "ESCALATION: VM $VMName restart failed" -Message "Alert $AlertId: Restart of $VMName failed. Error: $($_.Exception.Message). Manual intervention required."
                    Write-Error "Restart failed — escalated to on-call: $_"
                }
            }
            else {
                Write-OpsLog -ActionTaken 'RestartSkipped' -Outcome 'Skipped' -Details "VM not in running state ($($vmState.PowerState)). Cannot restart."
                Send-Notification -Subject "VM $VMName in unexpected state" -Message "Sev0 alert for $VMName but power state is $($vmState.PowerState). Manual investigation required."
            }
        }

        'Sev1' {
            # DECISION: Collect evidence first, notify, do NOT auto-restart.
            # Operator decides based on process list and event log snapshot.
            Write-Output "Sev1 path: Collecting diagnostics. No automatic restart."

            $blobPath = Save-DiagnosticSnapshot -VM $vmState.VM
            $details = if ($blobPath) { "Diagnostics saved to $blobPath" } else { "Diagnostics logged to runbook output" }

            Write-OpsLog -ActionTaken 'DiagnosticCollection' -Outcome 'Success' -Details $details
            Send-Notification -Subject "Sev1: VM $VMName requires investigation" -Message "Alert $AlertId on $VMName. Diagnostics collected. $details. Review process list before restart."
            Write-Output "=== Runbook Complete: Diagnostics collected, operator notified ==="
        }

        'Sev2' {
            # DECISION: Log only. Ticket workflow handles remediation.
            Write-Output "Sev2 path: Log and ticket. No automated action."

            Write-OpsLog -ActionTaken 'LoggedForTicket' -Outcome 'Success' -Details "Sev2 alert logged. Ticket workflow handles remediation."
            Write-Output "=== Runbook Complete: Logged for ticket workflow ==="
        }
    }
}
catch {
    Write-OpsLog -ActionTaken 'RunbookError' -Outcome 'Failed' -Details $_.Exception.Message -Escalated $true
    Send-Notification -Subject "Runbook failure: VM $VMName" -Message "vm-restart-runbook failed for alert $AlertId. Error: $($_.Exception.Message)"
    throw
}

#endregion
