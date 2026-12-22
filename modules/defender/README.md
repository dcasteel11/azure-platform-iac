# defender module

Writes every Microsoft Defender for Cloud plan into code, pinned to the **Free** tier, so a paid plan switched on by hand becomes drift that is reported and reverted.

## Purpose

Defender for Cloud is already on for every Azure subscription at no cost. Its free tier, **Foundational CSPM** (the `CloudPosture` plan on Free), gives a secure score and a list of security recommendations for the resources you have, for example "Key Vaults should have deletion protection enabled".

The paid plans (Defender for Servers, Storage, Key Vault, App Service and so on) add threat detection and are billed per resource, for example per server or per storage account each month. Anyone with Contributor on the subscription can switch one on in the portal, and on a free account that quietly starts a bill.

This module closes that gap with three layers:

| Layer | What happens when someone enables a paid plan |
|-------|----------------------------------------------|
| This module | The plan's tier is in state as `Free`, so the change is drift |
| Daily drift check (step 12) | Lists `module.defender[0].azurerm_security_center_subscription_pricing.this["<plan>"]` in the `drift` issue |
| Alerts module (step 14) | Emails Owners within minutes (`defender-plan-write` alert) |
| Next approved apply | Sets the plan back to Free |

## How it works

- A Defender "pricing" is not something you create. Every subscription already has one per plan. Terraform reads it, compares the tier, and updates it when it differs. The first apply therefore changes nothing in Azure on a new free account; it only takes the plans under management.
- Removing a plan from `plans`, or `terraform destroy`, sets that plan back to Free. It never deletes anything.
- A plan set to `Standard` fails the plan with a clear error unless `allow_paid_plans = true` is also set. One typo cannot start a bill.

## Cost

$0. Only Free tiers are set by default. The free secure score and recommendations need no extra resources.

## Inputs

| Name | Type | Default | Description |
|------|------|---------|-------------|
| `plans` | map(string) | 11 plans, all `"Free"` | Plan (resource type) => tier, `Free` or `Standard`. Plans not listed are left as they are in Azure |
| `allow_paid_plans` | bool | `false` | Must be `true` before any plan can be `Standard` |

Default plans: `AppServices`, `Arm`, `CloudPosture`, `Containers`, `CosmosDbs`, `KeyVaults`, `OpenSourceRelationalDatabases`, `SqlServerVirtualMachines`, `SqlServers`, `StorageAccounts`, `VirtualMachines`. `AI` and `Api` are accepted but not managed by default. The retired plans `ContainerRegistry`, `KubernetesService` and `Dns` are rejected, because Azure folded them into `Containers` and `Arm`.

## Outputs

| Name | Description |
|------|-------------|
| `plan_tiers` | Map of plan => tier for every managed plan |
| `paid_plans` | Sorted list of managed plans on `Standard`. Empty by default |

## Usage

```hcl
module "defender" {
  source = "./modules/defender"
  count  = var.defender_free_tier_enabled ? 1 : 0
}
```

To try a paid plan on purpose (for example Defender for Key Vault while learning), copy the default map from [variables.tf](variables.tf), change the one plan, and set `allow_paid_plans = true` in the same pull request. Passing `plans` replaces the whole default map. The plan output then shows `tier = "Free" -> "Standard"` for that one plan:

```hcl
module "defender" {
  source = "./modules/defender"

  plans = {
    AppServices                   = "Free"
    Arm                           = "Free"
    CloudPosture                  = "Free"
    Containers                    = "Free"
    CosmosDbs                     = "Free"
    KeyVaults                     = "Standard" # paid: billed per vault
    OpenSourceRelationalDatabases = "Free"
    SqlServerVirtualMachines      = "Free"
    SqlServers                    = "Free"
    StorageAccounts               = "Free"
    VirtualMachines               = "Free"
  }
  allow_paid_plans = true
}
```

## See it in the portal

Portal > **Microsoft Defender for Cloud**:

- **Recommendations** and **Secure score**: the free findings for this subscription. They take up to 24 hours to appear after resources are created.
- **Environment settings** > your subscription > **Defender plans**: each plan should show **Off**. That page is what this module controls.

## Tests

```bash
terraform -chdir=modules/defender init -backend=false
terraform -chdir=modules/defender test
```

The tests use a mock provider, so they need no Azure account. They check that every default plan is Free, that a paid plan is blocked without `allow_paid_plans`, that it is allowed with it, and that an unknown tier or a retired plan is rejected.

## Design notes

- **Subscription-wide.** Plans apply to the whole subscription, so one environment (dev) owns them, like the budget, policy and alerts, and prod sets `defender_free_tier_enabled = false`.
- **First apply emails.** The first apply writes each plan once, and every write is a `Microsoft.Security/pricings/write` in the activity log, so the step 14 alert sends one email per plan (11) that one time. Later applies write nothing unless a tier changed.
- **Existing paid plan.** If a plan is already `Standard` when this module first runs, the provider may stop with "already exists, needs to be imported". That is a real finding: either import it and let the apply set it to Free, or turn it off in the portal first.
- **Busy errors.** Azure can reject parallel updates to plans on the same subscription with a `409 Conflict`. Running the deploy again finishes the rest; nothing is left half-changed.
- **Security contact.** Defender's email settings (who gets high-severity alerts) are not set here, because the free tier produces recommendations, not threat alerts. Revisit with the first paid plan.
- **Why not Azure Policy?** The built-in Defender policies exist to switch plans on (DeployIfNotExists), not to keep them off, so blocking a paid plan would need a custom policy. Code plus drift detection plus an activity log alert gives the same protection with pieces the platform already has. See [ADR 0016](../../docs/decisions/0016-defender-free-tier-as-code.md).
- **Checkov skips.** Checkov expects every plan on Standard and would block the merge (ADR 0027). The resource carries one `#checkov:skip=<ID>:<reason>` line per Defender check, so the accepted risk is written next to the code it is about. If you switch a plan to `Standard` on purpose, the skip for that plan can go.
