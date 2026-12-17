# alerts module

Emails you within minutes when something security-relevant happens in the subscription, or when Azure reports a problem that affects it.

## Purpose

The activity log (step 7) already records every create, change and delete, and Azure Policy (step 10) blocks some changes. But a log that nobody reads protects nothing, and policy cannot block a person with the right role from granting themselves more access or deleting a guardrail. This module turns the handful of activity log entries that matter for security into email:

| Alert key | Activity log operation | Why it matters |
|-----------|------------------------|----------------|
| `role-assignment-write` | `Microsoft.Authorization/roleAssignments/write` | Someone was given access |
| `role-assignment-delete` | `Microsoft.Authorization/roleAssignments/delete` | Someone's access was removed |
| `policy-assignment-delete` | `Microsoft.Authorization/policyAssignments/delete` | A guardrail was switched off |
| `policy-exemption-write` | `Microsoft.Authorization/policyExemptions/write` | A guardrail no longer applies to some resources |
| `key-vault-delete` | `Microsoft.KeyVault/vaults/delete` | Secrets are gone until someone recovers the vault |
| `nsg-rule-write` | `Microsoft.Network/networkSecurityGroups/securityRules/write` | Network access may have opened up |
| `nsg-rule-delete` | `Microsoft.Network/networkSecurityGroups/securityRules/delete` | Network rules changed |
| `resource-lock-delete` | `Microsoft.Authorization/locks/delete` | A delete lock was removed, so prod resources can be deleted again (see [modules/resource-locks](../resource-locks/)) |
| `defender-plan-write` | `Microsoft.Security/pricings/write` | A Defender plan changed, which may start a per-resource bill (see [modules/defender](../defender/)) |
| `service-health` | Service Health: Incident, ActionRequired, Security | Azure outage, security advisory, or something you must act on |

## How it works

- **Action group** (`ag-plat-dev-eus-001`): *who* is told and *how*. By default it emails every user who holds the **Owner** role directly on the subscription, so no address is written in code. Optional extra addresses come from `contact_emails`, which is sensitive and never appears in plan output.
- **Activity log alerts**: *what* triggers it. Each rule matches one operation on the whole subscription and only the `Succeeded` entry, so one change sends one email (every operation also logs a `Started` entry).
- **Service Health alert**: Azure's own notices about services this subscription uses, in any region.

## Cost

$0 for this lab. Activity log alerts are free, and an action group's first 1,000 emails a month are free. No Log Analytics query is involved, so nothing is added to the workspace's daily cap.

## Inputs

| Name | Type | Default | Description |
|------|------|---------|-------------|
| `resource_group_name` | string | required | Resource group for the action group and rules (the core group). The rules still watch the whole subscription |
| `subscription_id` | string | required | `/subscriptions/<guid>`, from `data.azurerm_subscription.current.id` |
| `action_group_name` | string | required | For example `module.naming.names.action_group` |
| `action_group_short_name` | string | `"plat-alerts"` | Sender name in emails, 1 to 12 characters |
| `name_suffix` | string | required | Rule names are `alert-<key>-<name_suffix>` |
| `enabled` | bool | `true` | Switch every rule off without deleting it |
| `contact_roles` | list(string) | `["Owner"]` | Owner, Contributor, Monitoring Contributor or Monitoring Reader |
| `contact_emails` | list(string), sensitive | `[]` | Extra addresses, passed at run time only |
| `administrative_operations` | map(object) | the 9 operations above | Key is a short label, value has `operation_name` and `description` |
| `service_health_events` | list(string) | `["Incident", "ActionRequired", "Security"]` | Empty list means no Service Health alert |
| `tags` | map(string) | `{}` | For example `module.naming.tags` |

## Outputs

| Name | Description |
|------|-------------|
| `action_group_id` | ID of the action group, so later alerts can reuse it |
| `action_group_name` | Name of the action group |
| `alert_names` | Names of every alert rule created |

## Usage

```hcl
module "alerts" {
  source = "./modules/alerts"

  resource_group_name = module.resource_groups.names["core"]
  subscription_id     = data.azurerm_subscription.current.id
  action_group_name   = module.naming.names.action_group
  name_suffix         = "plat-dev-eus-001"
  contact_emails      = var.budget_contact_emails
  tags                = module.naming.tags
}
```

To watch another operation, add an entry to the `default` map of `administrative_operations` in [variables.tf](variables.tf), for example when someone deletes a resource group:

```hcl
    resource-group-delete = {
      operation_name = "Microsoft.Resources/subscriptions/resourceGroups/delete"
      description    = "A resource group and everything in it was deleted."
    }
```

Passing `administrative_operations` from the root module instead replaces the whole default list, so copy the defaults you want to keep.

## Tests

```bash
terraform -chdir=modules/alerts init -backend=false
terraform -chdir=modules/alerts test
```

The tests use a mock provider, so they need no Azure account. They check the default rules, that only `Succeeded` events alert, that Owners are the default receiver, that extra emails become receivers, that rules can be switched off, and that bad inputs are rejected.

## Design notes

- **Expected noise.** The pipeline itself writes role assignments (Key Vault roles, step 10) and NSG rules (step 8). Those applies also send an email. That is on purpose: a change you approved and a change you did not look the same in the activity log, and the email is the cue to check which it was. Use `enabled = false` for a large planned change.
- **Who is emailed.** An Azure Resource Manager role receiver only reaches users assigned the role directly on the subscription, not members of a group that holds it. On a free account the account owner is a direct Owner, so this works with no address in code. In a company, use a shared mailbox in `contact_emails` or a Monitoring Reader group of named people.
- **Subscription-wide.** Like the budget and policy, these rules watch the whole subscription, so one environment (dev) owns them and prod sets `alerts_enabled = false`.
- **Why not Log Analytics alerts?** A log search alert could match more complex patterns (for example, a role granted by anyone other than the pipeline), but each rule is billed per evaluation. Activity log alerts are free and fast, which fits this lab. See ADR 0015.
