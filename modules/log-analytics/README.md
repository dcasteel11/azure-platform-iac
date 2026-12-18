# log-analytics module

Creates a [Log Analytics workspace](https://learn.microsoft.com/azure/azure-monitor/logs/log-analytics-workspace-overview), the central place where platform logs land and can be searched with KQL, plus diagnostic settings that send logs into it. Sized to stay inside the free allowance.

## Why

- **One place to look.** When something breaks or someone asks "who deleted that?", the answer should be one query away. Later steps (Key Vault, networking, policy, the workload) send their diagnostics to this workspace.
- **Activity log as an audit trail.** The subscription activity log records every create, change and delete, policy decision and service health event. Azure shows it in the portal for 90 days, but only a workspace makes it queryable, joinable and alertable. Activity log ingestion is free.
- **Workspace audit.** The workspace logs who ran which queries against it. Low volume, and it answers "who looked at this data?" in a security review.

## Free tier limits

| Item | Free allowance | What this module does |
|------|----------------|-----------------------|
| SKU | `PerGB2018` is the only SKU for new workspaces. The legacy `Free` SKU is retired | Uses `PerGB2018` |
| Ingestion | First 5 GB per billing account per month | `daily_quota_gb = 0.15` (about 4.5 GB a month) |
| Retention | First 31 days | `retention_in_days = 30` |
| Activity log | Ingestion is free | Sent when `activity_log_enabled = true` |

The daily quota is a hard stop: once it is reached, new data is dropped until the workspace's daily reset hour, which Azure picks and which differs per workspace. Azure can overshoot the cap slightly. For a lab that is the right trade. For production you would raise or remove the cap.

## Volume alert

The cap fails silently, and the Key Vault audit log is dropped along with everything else. Set `volume_alert` to get an email first: a log search alert adds up the billable data of the last 24 hours every hour and emails the action group above 80% of the cap (80 MB for dev's 0.10 GB). It sends one email when it fires and one when the volume is back under the threshold.

A log search alert is billed per rule: about $0.50 a month when it runs every 15 minutes or less often, and more when it runs faster. That is why it is off unless asked for.

## Inputs

| Name | Type | Default | Description |
|------|------|---------|-------------|
| `name` | string | required | Workspace name, 4 to 63 characters. Pass `module.naming.names.log_analytics_workspace` |
| `location` | string | required | Azure region |
| `resource_group_name` | string | required | Usually the `core` group: `module.resource_groups.names["core"]` |
| `tags` | map(string) | required | Pass `module.naming.tags` |
| `retention_in_days` | number | `30` | 30 to 730. Free up to 31 |
| `daily_quota_gb` | number | `0.15` | Daily ingestion cap. `-1` for no cap, otherwise at least `0.023` |
| `activity_log_enabled` | bool | `false` | Send the subscription activity log here. Enable in one environment only |
| `subscription_id` | string | `null` | `/subscriptions/<guid>`, required when `activity_log_enabled` is true |
| `activity_log_categories` | list(string) | all eight | Activity log categories to send |
| `workspace_audit_enabled` | bool | `true` | Send the workspace audit log (queries run) to itself |
| `volume_alert` | object | `null` | `action_group_id` to email, and `percent` of the daily cap (10 to 95, default 80). `null` creates no alert |

## Outputs

| Name | Description |
|------|-------------|
| `id` | Resource ID. Pass to `log_analytics_workspace_id` in other diagnostic settings |
| `name` | Workspace name |
| `workspace_id` | Workspace GUID used by agents and some APIs |
| `activity_log_enabled` | True when this workspace receives the subscription activity log |
| `volume_alert_name` | Name of the volume alert rule, or null |

## Usage

```hcl
data "azurerm_subscription" "current" {}

module "log_analytics" {
  source = "./modules/log-analytics"

  name                = module.naming.names.log_analytics_workspace
  location            = var.location
  resource_group_name = module.resource_groups.names["core"]
  tags                = module.naming.tags

  activity_log_enabled = true
  subscription_id      = data.azurerm_subscription.current.id

  # Optional: warn at 80% of the daily cap (about $0.50 a month)
  volume_alert = {
    action_group_id = module.alerts[0].action_group_id
  }
}

# A later module sends its own logs to the same workspace:
resource "azurerm_monitor_diagnostic_setting" "key_vault" {
  name                       = "diag-to-log"
  target_resource_id         = azurerm_key_vault.this.id
  log_analytics_workspace_id = module.log_analytics.id

  enabled_log {
    category_group = "audit"
  }
}
```

## Design notes

- **One workspace per environment, one activity log setting per subscription.** dev and prod each get a workspace, so prod data never mixes with dev. The activity log setting is subscription-wide and this lab has one subscription, so only dev creates it (`activity_log_enabled = true` in `environments/dev.tfvars`). With a subscription per environment, both would turn it on. See ADR 0008.
- **Precondition on the workspace.** If `activity_log_enabled` is true but `subscription_id` is missing, the plan stops with a clear message instead of a provider error.
- **No `log_analytics_destination_type`.** The activity log always lands in the `AzureActivity` table, so the setting does not apply at subscription scope.
- **Public query and ingestion are left on.** Private Link for the workspace (Azure Monitor Private Link Scope) is on the "Later" list with private endpoints. Access is still controlled by Entra ID and RBAC.
- **Retention lowered later costs nothing, raised costs money.** Changing `retention_in_days` is an in-place update, not a replacement.

- **A rolling 24 hours, not the cap's own day.** The cap counts from the reset hour, which Terraform cannot read. A rolling day needs no reset hour and can only warn early, never late: it always holds at least as much data as the current cap period. The `Usage` table itself lags behind ingestion, so a sudden flood can still hit the cap before the email arrives.

## Tests

```bash
cd modules/log-analytics
terraform init -backend=false
terraform test
```

The tests use `mock_provider "azurerm"`, so they need no Azure account. They check that the defaults stay inside the free tier, that the activity log setting sends all eight categories to the subscription, and that bad input is rejected: retention under 30 days, a daily cap below 0.023 GB, an unknown category, and activity log enabled without a subscription. For the volume alert they check that it is off by default, that the threshold follows the cap and the percentage, and that it is rejected without a cap or at 100%.

## Useful queries

Run these in the portal under the workspace, **Logs**:

```kusto
// Who changed what in the last day
AzureActivity
| where TimeGenerated > ago(1d)
| where ActivityStatusValue == "Success"
| project TimeGenerated, Caller, OperationNameValue, ResourceGroup, _ResourceId
| order by TimeGenerated desc

// How much data each table ingested this month (watch the free 5 GB)
Usage
| where TimeGenerated > startofmonth(now())
| summarize GB = sum(Quantity) / 1000 by DataType
| order by GB desc
```
