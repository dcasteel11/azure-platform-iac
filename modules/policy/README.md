# policy module

Assigns Microsoft's built-in [Azure Policy](https://learn.microsoft.com/azure/governance/policy/overview) definitions to a subscription, so guardrails are enforced by Azure on every request, not only by this Terraform code. Policy assignments are free.

## Why

Naming and tags in Terraform are conventions: someone using the portal or the CLI can ignore them. Azure Policy checks every create and update request against rules before Azure carries it out, whoever sends it, and lists existing resources that break a rule in **Policy > Compliance**.

- **Definition**: the rule (for example "Allowed locations"). Microsoft ships hundreds of built-in ones.
- **Assignment**: applies a definition to a scope (here the subscription) with parameters (for example `["eastus"]`).
- **Effect**: what happens to a request that breaks the rule. `Deny` blocks it, `Audit` only records it.
- **Enforcement mode**: `enforce = false` ("DoNotEnforce") evaluates and reports but never blocks, whatever the effect. It is the safe way to roll out a new rule.

## What it assigns

| Assignment (with `name_prefix = "plat"`) | Built-in definition | Default |
|------------------------------------------|---------------------|---------|
| `plat-allowed-locations` | Allowed locations (`e56962a6-...`) | Deny outside `allowed_locations`. Resources with location `global` (DNS zones) are not affected |
| `plat-allowed-locations-rg` | Allowed locations for resource groups (`e765b5de-...`) | Deny outside `allowed_locations` |
| `plat-deny-nic-public-ip` | Network interfaces should not have public IPs (`83a86a26-...`) | Deny. Turn off with `deny_nic_public_ip_enabled = false` |
| `plat-require-tag-<tag>` | Require a tag on resources (`871b6d14-...`) | One per tag, audit only until `require_tags_enforced = true` |
| `plat-require-rg-tag-<tag>` | Require a tag on resource groups (`96670d01-...`) | One per tag, audit only until `require_tags_enforced = true` |

With the five required tags from `modules/naming`, that is 13 assignments. Every assignment has a non-compliance message, so whoever is blocked sees how to fix it.

## Inputs

| Name | Type | Default | Description |
|------|------|---------|-------------|
| `subscription_id` | string | required | `/subscriptions/<guid>`. Pass `data.azurerm_subscription.current.id` |
| `name_prefix` | string | `"plat"` | 2 to 10 lowercase letters or digits, put in front of every assignment name |
| `allowed_locations` | list(string) | required | At least one region, as Azure names (`eastus`, not `East US`) |
| `allowed_locations_effect` | string | `"Deny"` | `Deny`, `Audit` or `Disabled` |
| `required_tag_keys` | list(string) | `[]` | Pass `module.naming.required_tag_keys` |
| `require_tags_enforced` | bool | `false` | `false` reports missing tags, `true` denies them |
| `deny_nic_public_ip_enabled` | bool | `true` | Assign the NIC public IP rule |
| `not_scopes` | list(string) | `[]` | Resource group or resource IDs excluded from every assignment |

## Outputs

| Name | Description |
|------|-------------|
| `assignment_ids` | Assignment IDs keyed by short name, for example `assignment_ids["allowed-locations"]` |
| `assignment_names` | Sorted assignment names |
| `enforced_assignment_names` | The assignments that block requests |

## Usage

```hcl
data "azurerm_subscription" "current" {}

module "policy" {
  source = "./modules/policy"

  subscription_id   = data.azurerm_subscription.current.id
  allowed_locations = ["eastus"]
  required_tag_keys = module.naming.required_tag_keys

  # Start in audit mode, look at Policy > Compliance, then enforce.
  require_tags_enforced = false
}
```

## Checking it worked

```bash
# assignments on the subscription
az policy assignment list --query "[?starts_with(name, 'plat-')].{name:name, enforce:enforcementMode}" -o table

# non-compliant resources (results appear up to 30 minutes after assignment)
az policy state list --filter "complianceState eq 'NonCompliant'" \
  --query "[].{policy:policyAssignmentName, resource:resourceId}" -o table

# prove the location rule: this should fail with RequestDisallowedByPolicy
az group create --name rg-policy-test --location westus
```

## Permissions

Creating assignments needs `Microsoft.Authorization/policyAssignments/write`, which Contributor does not have. The bootstrap script gives the pipeline **Resource Policy Contributor** on the subscription. Assignments with `Deny` effects need no managed identity; only `DeployIfNotExists` and `Modify` effects do, and none are used here.

## Design notes

- **Built-in definitions only**, written as fixed GUIDs (the same in every tenant) instead of a data source lookup, so a plan makes no extra API call and the tests run without Azure.
- **One assignment per rule** instead of an initiative (policy set), so each compliance result is readable and each rule can be exempted on its own. Move to an initiative if the list grows.
- **Audit first for tags.** Azure creates some resources itself without your tags, for example `NetworkWatcherRG` when the first VNet is created. Denying immediately would make those fail quietly. Look at the compliance view, fix or exclude (`not_scopes`), then enforce.
- **`enabled` flag in one map.** Every assignment is an entry in one local map and a single `for_each` resource, so adding a rule is one map entry, and switching one off removes only that entry from state.
- **Scope.** Subscription-level, because a free account has no management groups. In a real tenant, the same module would assign at a management group so every subscription inherits it.

## Tests

```bash
cd modules/policy
terraform init -backend=false
terraform test
```

The tests use `mock_provider "azurerm"`, so they need no Azure account. They check the default set of 9 assignments for three tags, names, parameters, which ones are enforced, the non-compliance messages, the switches (enforce tags, NIC rule off, Audit effect, several regions) and that bad input is rejected: no regions, a display-name region, an unknown effect, a bad subscription ID and a bad tag key.
