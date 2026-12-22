# -----------------------------------------------------------------------------
# Log Analytics workspace and diagnostic settings
#
# The workspace is the central place where logs land and can be searched with
# KQL (Kusto Query Language). Later steps (Key Vault, networking, policy, the
# workload) send their diagnostics here, so it is created early.
#
# Cost on a free account:
#   - PerGB2018 (pay as you go) is the only SKU new workspaces can use. The
#     old "Free" SKU is retired for new subscriptions.
#   - The first 5 GB of ingestion per billing account per month is free.
#   - Retention up to 31 days is free, so 30 days costs nothing.
#   - Azure Activity log data is free to ingest.
#   - daily_quota_gb is a hard cap: when it is hit, ingestion stops until the
#     workspace's daily reset hour (Azure picks it, it differs per workspace).
#     0.15 GB a day is about 4.5 GB a month, inside the free 5 GB.
#   - The optional volume alert is a log search alert, which is not free:
#     about $0.50 a month for the one rule.
# -----------------------------------------------------------------------------

resource "azurerm_log_analytics_workspace" "this" {
  name                = var.name
  location            = var.location
  resource_group_name = var.resource_group_name
  sku                 = "PerGB2018"
  retention_in_days   = var.retention_in_days
  daily_quota_gb      = var.daily_quota_gb
  tags                = var.tags

  lifecycle {
    # Checked here, on a resource that is always planned, so the plan stops
    # with a clear message before the activity log setting is even built.
    precondition {
      condition     = !var.activity_log_enabled || var.subscription_id != null
      error_message = "activity_log_enabled is true, so subscription_id must be set. Pass data.azurerm_subscription.current.id."
    }
  }
}

# Subscription activity log -> workspace.
#
# The activity log records every control plane action in the subscription:
# who created, changed or deleted what, policy decisions, service health
# events. Azure keeps it for 90 days on its own, but only in the portal.
# Sending it to the workspace makes it queryable with KQL, joinable with other
# logs and usable for alerts.
#
# This is a subscription-wide setting, so only one environment should own it
# (see activity_log_enabled in the root variables and environments/*.tfvars).
resource "azurerm_monitor_diagnostic_setting" "activity_log" {
  count = var.activity_log_enabled ? 1 : 0

  name                       = "diag-${var.name}"
  target_resource_id         = var.subscription_id
  log_analytics_workspace_id = azurerm_log_analytics_workspace.this.id

  dynamic "enabled_log" {
    for_each = toset(var.activity_log_categories)

    content {
      category = enabled_log.value
    }
  }
}

# Workspace audit log -> the same workspace.
#
# Records who ran which queries against the workspace. Useful evidence for
# security reviews ("who looked at this data?") and very low volume.
resource "azurerm_monitor_diagnostic_setting" "workspace_audit" {
  count = var.workspace_audit_enabled ? 1 : 0

  name                       = "diag-audit"
  target_resource_id         = azurerm_log_analytics_workspace.this.id
  log_analytics_workspace_id = azurerm_log_analytics_workspace.this.id

  enabled_log {
    category_group = "audit"
  }
}

# Volume alert: an email before the daily cap is hit.
#
# The cap protects the bill, but it fails silently: once it is reached, Azure
# drops everything sent to the workspace, including the Key Vault audit log.
# This rule adds up the billable data of the last 24 hours every hour and
# emails the action group when it passes volume_alert.percent of the cap,
# while there is still time to find the noisy source.
#
# Usage is a table Azure fills in every workspace: how many MB each table
# ingested, and whether it is billable. Free data (the activity log) does not
# count toward the cap, so it is filtered out here too.
resource "azurerm_monitor_scheduled_query_rules_alert_v2" "volume" {
  # Only whether volume_alert is null decides the count. The action group ID
  # inside it may still be unknown on the first plan, and that is fine.
  count = var.volume_alert != null ? 1 : 0

  name                = "alert-log-volume-${var.name}"
  location            = var.location
  resource_group_name = var.resource_group_name
  tags                = var.tags
  description         = "Billable log data in the last 24 hours passed ${var.volume_alert.percent}% of the workspace's ${var.daily_quota_gb} GB daily cap. At 100% Azure drops new logs. See docs/runbook.md."
  severity            = 2 # Warning

  # A rolling 24 hours, checked every hour. Evaluating more often than every
  # 15 minutes costs more; less often than that is not cheaper.
  scopes               = [azurerm_log_analytics_workspace.this.id]
  evaluation_frequency = "PT1H"
  window_duration      = "P1D"

  # Stateful: one email when the threshold is passed and one when the volume
  # is back under it, instead of an email every hour in between.
  auto_mitigation_enabled = true

  criteria {
    query = <<-KQL
      Usage
      | where IsBillable == true
      | summarize BillableMB = sum(Quantity)
    KQL

    metric_measure_column   = "BillableMB"
    time_aggregation_method = "Total"
    operator                = "GreaterThan"

    # Usage.Quantity is in MB, and Azure counts 1 GB as 1000 MB for billing.
    threshold = var.daily_quota_gb * 1000 * var.volume_alert.percent / 100

    failing_periods {
      minimum_failing_periods_to_trigger_alert = 1
      number_of_evaluation_periods             = 1
    }
  }

  action {
    action_groups = [var.volume_alert.action_group_id]
  }

  lifecycle {
    precondition {
      condition     = var.daily_quota_gb > 0
      error_message = "volume_alert is a percentage of the daily cap, so daily_quota_gb must be set (not -1)."
    }
  }
}
