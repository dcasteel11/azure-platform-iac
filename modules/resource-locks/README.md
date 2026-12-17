# resource-locks module

Puts a `CanNotDelete` management lock on each resource group it is given. The root module uses it for prod only (`resource_group_locks_enabled = true` in [environments/prod.tfvars](../../environments/prod.tfvars)). Locks are free.

## Purpose

RBAC decides *who* may delete something. A lock adds a second, separate step: while it is there, **nobody** can delete the locked group or anything inside it, not even an Owner, until the lock itself is removed. Removing a lock needs `Microsoft.Authorization/locks/delete`, which Contributor does not have. So these all fail with `ScopeLocked` in a locked prod group:

- deleting the resource group in the portal, or with `az group delete`
- deleting the Key Vault, a VNet or the Static Web App by mistake
- a leaked Contributor token used to wipe prod

Removing a lock is also emailed to subscription Owners within minutes (the `resource-lock-delete` rule in [modules/alerts](../alerts/)).

## What a lock blocks, and what it does not

| Action in a locked group | Result |
|--------------------------|--------|
| Read anything | Allowed |
| Create a resource, change a setting | Allowed |
| Upload the site to the Static Web App | Allowed (it is not an Azure Resource Manager delete) |
| Read or write Key Vault secrets | Allowed (data plane, locks only cover the control plane) |
| Delete the group or any resource in it | **Blocked** |
| Delete a child resource: an NSG rule, a diagnostic setting, a role assignment | **Blocked** (locks are inherited) |
| A Terraform change that **replaces** a resource (`-/+` in the plan) | **Blocked**, because a replace starts with a delete |

The last two rows are the price of the lock: a planned change in prod that removes or replaces something needs the lock lifted first. See [Change something a lock protects](../../docs/runbook.md#change-something-a-lock-protects) in the runbook.

## Inputs

| Name | Type | Default | Description |
|------|------|---------|-------------|
| `scopes` | map(string) | required | Key to resource ID, for example `{ core = "/subscriptions/<guid>/resourceGroups/rg-plat-core-prod-eus-001" }`. Pass `module.resource_groups.ids`. Must be a resource group or a resource inside one, never the whole subscription |
| `lock_level` | string | `"CanNotDelete"` | Only `CanNotDelete` is accepted (see design notes) |
| `name` | string | `"cannot-delete"` | Lock name, shown under **Settings > Locks**. Unique per scope, so every group can use the same name |
| `notes` | string | says it is managed by Terraform and points to the runbook | Text shown next to the lock in the portal, at most 512 characters |

## Outputs

| Name | Description |
|------|-------------|
| `ids` | Lock IDs keyed like `scopes` |
| `locked_scopes` | Resource IDs that carry a lock, keyed like `scopes` |

## Usage

```hcl
module "resource_locks" {
  source = "./modules/resource-locks"
  count  = var.resource_group_locks_enabled ? 1 : 0

  scopes = module.resource_groups.ids

  # Every module that puts resources in these groups. Terraform then creates
  # the locks after everything else, and deletes them first on destroy.
  depends_on = [
    module.log_analytics,
    module.network,
    module.key_vault,
    module.static_web_app,
    module.alerts,
  ]
}
```

Check it in Azure after an apply:

```bash
az lock list --resource-group rg-plat-core-prod-eus-001 -o table
az group delete --name rg-plat-core-prod-eus-001    # answer n; with --yes it fails with ScopeLocked
```

## Permissions

The identity that applies needs `Microsoft.Authorization/locks/write` and `delete`. Contributor only has `read`. [bootstrap/bootstrap.sh](../../bootstrap/bootstrap.sh) creates a custom role, **Resource Lock Operator (plat)**, with exactly the three lock actions and assigns it to the GitHub identity. The only built-in roles with lock rights are Owner and User Access Administrator, which could also grant any access, so a custom role is the smallest grant that works. Plans (pull requests and the drift check) only need `read`, which Contributor already has.

## Tests

```bash
cd modules/resource-locks
terraform init -backend=false
terraform test
```

`tests/resource_locks.tftest.hcl` uses a mock azurerm provider, so it needs no Azure account. It checks that one `CanNotDelete` lock is planned per scope with the default name and notes, and that `ReadOnly`, a subscription scope, an empty map and a lock name with a `/` are rejected at plan time.

## Design notes

- **`CanNotDelete` only, never `ReadOnly`.** A ReadOnly lock blocks every write, and also some POST calls that look like reads: listing storage keys, or reading the Static Web App deployment token the pipeline's site upload needs. It would quietly break every prod deploy.
- **Ordering with `depends_on`.** A lock does not reference the resources in its group, so Terraform would otherwise create and delete it in parallel with them. With `depends_on` on the modules that fill the groups, the lock is created last, and on `terraform destroy` it is removed first, so a destroy works in one step instead of failing halfway with `ScopeLocked`.
- **A separate module, not part of resource-groups.** The lock has to wait for every resource in the group, while the groups have to exist before anything else. Putting both in one module would make that ordering impossible without a dependency cycle.
- **Resource groups, not the subscription.** A subscription lock blocks deletes everywhere in the subscription, including groups Azure creates on its own (`NetworkWatcherRG`), dev, and anything you create by hand to try something out. Locking only the groups this code owns keeps the lock as small as what it protects. The scope validation rejects a subscription ID.
- **Only prod.** dev is a lab that gets torn down and rebuilt, so a lock there would only get in the way. dev also stays deployable without the lock role.
