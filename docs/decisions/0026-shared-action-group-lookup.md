# 0026. prod finds dev's action group by name instead of creating its own

- Status: Accepted
- Date: 2026-12-21

## Context

ADR 0025 added a log volume alert to dev only. prod needs it more: its daily cap is half of dev's (0.05 GB), so it fills up sooner, and when it does Azure drops prod's Key Vault audit log.

The alert needs an action group to email. The only one is in dev's `core` resource group, created by [modules/alerts](../../modules/alerts/) (ADR 0015) and recorded in dev's state. prod has a separate state file and `alerts_enabled = false`, because the activity log alerts in that module cover the whole subscription.

Options considered:

- **A second action group in prod.** Simple, but it is a second copy of the recipient list that can drift from dev's, and turning on `alerts_enabled` in prod to get it would duplicate every subscription-wide alert email.
- **Read dev's state with `terraform_remote_state`.** Works, but prod would need read access to dev's whole state file, which holds every attribute of every dev resource, and it ties prod to dev's output names.
- **Put the action group ID in `prod.tfvars`.** The ID contains the subscription ID, and the tfvars files are public.
- **Look it up by name with `data "azurerm_monitor_action_group"`.** The first version of this step. The prod plan on the pull request failed with "was not found", because dev's action group (step 14) had not been applied yet. A data source for a single resource treats "missing" as an error, so prod could never be planned before dev, not even on a new account.
- **Search by name with `data "azurerm_resources"`.** Returns a list, empty when nothing matches, so the plan can decide what to do.

## Decision

- prod searches for dev's action group with `data "azurerm_resources"` (type `Microsoft.Insights/actionGroups`, by name) and keeps the match in dev's `core` resource group. The name and resource group come from a second call of [modules/naming](../../modules/naming/) with `environment = var.alerts_owner_environment`, so the convention lives in one place.
- When it is found, prod creates the alert and sends to it. When it is not, prod leaves the alert out and a `check` block prints a warning in the plan that says why. A check block warns but never fails a plan.
- New root input `alerts_owner_environment`, set to `"dev"` in prod. Validations: it must be empty when `alerts_enabled = true`, it cannot name the environment itself, and `log_volume_alert_enabled` needs either `alerts_enabled` or this.
- `log_volume_alert_enabled = true` in prod.

## Consequences

- prod's alert emails the same people as every other alert, with one list to maintain.
- prod can always be planned. Before dev's action group exists, the plan warns and has no alert; the first prod plan after dev's apply adds it. The daily drift check reports that as a planned change, so it does not go unnoticed.
- If someone renames or deletes dev's action group, prod's next apply removes prod's alert, with the warning in the plan. Read prod plans for a destroyed `volume[0]` (the [runbook](../runbook.md#pipeline-failures) lists the warning).
- dev and prod must share workload, location and instance for the name to match. True in this lab; a prod in another region would need its own action group.
- One more alert rule, about $0.50 a month, so about $1 a month for both. Still well under the $10 budget.
- Destroy order stays prod first, then dev (already the case in the runbook).
