# Architecture

This document describes what `azure-platform-iac` deploys, how the pieces connect, and how a change moves from a branch into Azure. It covers roadmap steps 1 to 12, the step 14 alerts and the step 15 Defender plans. For day-to-day operations see the [runbook](runbook.md); to set it up in your own subscription see [getting started](getting-started.md).

## Summary

The platform is a small Azure landing zone managed entirely as code, sized for an Azure free account. It has four layers:

1. **Foundation**, created once by the [bootstrap script](../bootstrap/README.md): a locked-down storage account for Terraform state and an Entra ID identity that GitHub Actions logs in as, with no client secret.
2. **Subscription guardrails**, owned by the dev environment because there is one subscription: a monthly budget with email alerts, Azure Policy assignments, the subscription activity log sent to Log Analytics, and activity log alerts that email Owners about security changes and Service Health notices.
3. **Per-environment platform** (dev and prod, same code, different tfvars and state): resource groups, a Log Analytics workspace, a hub-and-spoke network, a Key Vault and a Static Web App on the Free plan.
4. **Pipelines**: `ci.yml` checks every change without touching Azure, `deploy.yml` plans on pull requests and applies on `main` after a human approves, and `drift.yml` checks every day that Azure still matches the code.

No passwords, client secrets or access keys exist anywhere in the design. GitHub proves who it is to Azure with short-lived OIDC tokens, and the state account has shared-key access turned off.

## Azure resources

```mermaid
flowchart TB
    subgraph SUB["Azure subscription (free account)"]
        direction TB

        subgraph GUARD["Subscription scope (owned by dev)"]
            direction LR
            BUD["Budget budget-plat-dev-eus-001<br/>$10 a month, alerts at 50%, 80%,<br/>forecast 100%"]
            POL["Policy assignments<br/>allowed locations, no public IP on NICs,<br/>5 required tags (audit)"]
            ACT["Activity log<br/>diagnostic setting"]
            ALR["Activity log alerts + action group<br/>roles, policy, Key Vault, NSG rules,<br/>Defender plans, Service Health,<br/>email to Owners"]
            DEF["Defender for Cloud plans<br/>all on Free: secure score and<br/>recommendations"]
        end

        subgraph TFS["rg-plat-tfstate-eus-001 (bootstrap)"]
            SA["Storage account stplattfstateeus001...<br/>container tfstate<br/>platform.dev.tfstate, platform.prod.tfstate"]
        end

        subgraph CORE["rg-plat-core-dev-eus-001"]
            direction TB
            LOG["Log Analytics log-plat-dev-eus-001<br/>30 days, 0.10 GB a day cap"]
            HUB["Hub VNet vnet-plat-hub-dev-eus-001<br/>10.10.0.0/24, subnet shared + NSG"]
            KV["Key Vault kv-plat-dev-eus...<br/>RBAC, firewall deny, soft delete"]
        end

        subgraph APPRG["rg-plat-app-dev-eus-001"]
            direction TB
            SPOKE["Spoke VNet vnet-plat-app-dev-eus-001<br/>10.11.0.0/24, subnets workload and<br/>private-endpoints, NSG on each"]
            SWA["Static Web App stapp-plat-dev-eus-001<br/>Free plan, eastus2"]
        end
    end

    HUB <-- "peering both ways" --> SPOKE
    ACT -- "every create, change, delete" --> LOG
    ACT -- "security-relevant changes" --> ALR
    DEF -. "plan changed by hand" .-> ACT
    KV -- "audit log" --> LOG
    HUB -- "NSG logs" --> LOG
    SPOKE -- "NSG logs" --> LOG
    POL -. "checks every request" .-> CORE
    POL -. "checks every request" .-> APPRG
    KV -. "optional private endpoint<br/>in hub shared subnet (off, about $8 a month)" .-> HUB
```

The diagram shows dev. prod has the same resource groups, workspace, network (`10.20` and `10.21`), Key Vault (30 day soft delete, purge protection) and Static Web App, plus a `CanNotDelete` lock on each of its two resource groups ([modules/resource-locks](../modules/resource-locks/)), but no budget, policy, activity log, alerts or Defender plans of its own, because those cover the whole subscription and dev already owns them.

### Resource inventory

| Layer | Resource | Name (dev) | Built by | Cost |
|-------|----------|------------|----------|------|
| Foundation | Resource group, storage account, `tfstate` container | `rg-plat-tfstate-eus-001`, `stplattfstateeus001<suffix>` | [bootstrap](../bootstrap/README.md) | Under $0.10 a month |
| Foundation | Entra app, service principal, 3 federated credentials, role assignments | `github-dcasteel11-azure-platform-iac` | [bootstrap](../bootstrap/README.md) | Free |
| Subscription | Consumption budget | `budget-plat-dev-eus-001` | [modules/budget](../modules/budget/) | Free |
| Subscription | Policy assignments | `plat-allowed-locations` and others | [modules/policy](../modules/policy/) | Free |
| Subscription | Activity log diagnostic setting | sends to the dev workspace | [modules/log-analytics](../modules/log-analytics/) | Inside the free 5 GB |
| Subscription | Action group and 10 activity log alerts (in the dev `core` group) | `ag-plat-dev-eus-001`, `alert-<key>-plat-dev-eus-001` | [modules/alerts](../modules/alerts/) | Free (first 1,000 emails a month) |
| Subscription | Defender for Cloud plans (11), all on the Free tier | not named, one per plan, for example `VirtualMachines` | [modules/defender](../modules/defender/) | Free |
| Environment | Resource groups `core` and `app` | `rg-plat-core-dev-eus-001`, `rg-plat-app-dev-eus-001` | [modules/resource-groups](../modules/resource-groups/) | Free |
| Environment | Log Analytics workspace | `log-plat-dev-eus-001` | [modules/log-analytics](../modules/log-analytics/) | Inside the free 5 GB |
| Environment | Log volume alert, 80% of the daily cap, emails dev's action group (prod finds it by name) | `alert-log-volume-log-plat-dev-eus-001` | [modules/log-analytics](../modules/log-analytics/) | About $0.50 a month per environment |
| Environment | Hub and spoke VNets, subnets, NSGs, peering | `vnet-plat-hub-dev-eus-001`, `vnet-plat-app-dev-eus-001` | [modules/network](../modules/network/) | Free (peering traffic is billed per GB, near zero here) |
| Environment | Key Vault and its audit log | `kv-plat-dev-eus<suffix>` | [modules/key-vault](../modules/key-vault/) | Fractions of a cent per 10,000 operations |
| Environment (prod only) | `CanNotDelete` lock on each resource group | `cannot-delete` | [modules/resource-locks](../modules/resource-locks/) | Free |
| Environment | Static Web App | `stapp-plat-dev-eus-001` | [modules/static-web-app](../modules/static-web-app/) | Free plan |

The `<suffix>` is four characters from a hash of the subscription ID, because storage account and Key Vault names are global. Subscription, tenant and client IDs are never written in this repo.

## Identity and access

```mermaid
flowchart LR
    subgraph GH["GitHub: dcasteel11/azure-platform-iac"]
        direction TB
        PR["pull_request runs<br/>deploy.yml plan"]
        MAIN["main branch runs<br/>deploy.yml plan and site,<br/>drift.yml"]
        ENVD["environment: dev<br/>dev apply, main only"]
        ENVP["environment: production<br/>prod apply, main only,<br/>required reviewer"]
    end

    OIDC["GitHub OIDC issuer<br/>token.actions.githubusercontent.com"]

    subgraph ENTRA["Microsoft Entra ID"]
        FED["Federated credentials<br/>pull-requests, main-branch,<br/>env-dev, env-production"]
        APP["App registration<br/>no client secret"]
        FED --- APP
    end

    subgraph AZ["Azure subscription"]
        R1["Contributor"]
        R2["Resource Policy Contributor"]
        R3["RBAC Administrator<br/>condition: Key Vault roles only"]
        R4["Storage Blob Data Contributor<br/>on the state account only"]
        R5["Resource Lock Operator (custom)<br/>locks read, write, delete only"]
    end

    PR --> OIDC
    MAIN --> OIDC
    ENVD --> OIDC
    ENVP --> OIDC
    OIDC -- "signed token, subject names<br/>repo + PR, branch or environment" --> FED
    APP -- "Azure access token, about 1 hour" --> AZ
```

| Who | Role and scope | Why |
|-----|----------------|-----|
| GitHub identity | Contributor (subscription) | Create and change resources. Cannot grant access or assign policy |
| GitHub identity | Resource Policy Contributor (subscription) | Manage the policy assignments in `modules/policy` |
| GitHub identity | Role Based Access Control Administrator (subscription) with an ABAC condition | Grant Key Vault roles in code (`key_vault_role_assignments`), and nothing else. See [ADR 0011](decisions/0011-azure-policy-and-delegated-role-assignments.md) |
| GitHub identity | Resource Lock Operator, a custom role with only the three `Microsoft.Authorization/locks` actions (subscription) | Manage the `CanNotDelete` locks on prod's resource groups. See [ADR 0024](decisions/0024-delete-locks-on-prod.md) |
| GitHub identity | Storage Blob Data Contributor (state account) | Read, write and lock state |
| Subscription owner | Storage Blob Data Contributor (state account) | Run Terraform from Cloud Shell or a laptop against the same state |
| People and apps that need secrets | Key Vault roles, granted in code | No access policies; the vault uses Azure RBAC only |

Entra ID only accepts a token whose subject exactly matches one federated credential: this repo's pull requests, its `main` branch, or its `dev` or `production` environment. Subjects use GitHub's ID-based format, so a different repo created later with the same name cannot log in. Both environments only accept jobs from `main`, so the environment subjects cannot be used from a feature branch; the rules are code in [github/](../github/README.md) ([ADR 0022](decisions/0022-github-environments-as-code.md)).

## Pipelines

| Workflow | Trigger | Touches Azure | What it does |
|----------|---------|---------------|--------------|
| [ci.yml](../.github/workflows/ci.yml) | Every push to `main` and every pull request | No | `terraform fmt -check`, `validate`, `terraform test` for every module, TFLint, Checkov (blocking, results in code scanning, [ADR 0027](decisions/0027-checkov-blocking-gate.md)), and a Markdown link check of the docs |
| [deploy.yml](../.github/workflows/deploy.yml) | Pull requests, push to `main`, manual | Yes (OIDC) | Plan dev and prod on pull requests. On `main`: for dev, plan, save the plan, apply that saved plan in the `dev` environment, upload [app/](../app/) and smoke test; then the same for prod, only if every dev job passed, waiting for approval in `production`. The steps live in the reusable [terraform-environment.yml](../.github/workflows/terraform-environment.yml) |
| [drift.yml](../.github/workflows/drift.yml) | Daily at 07:23 UTC, manual | Yes, read only | `terraform plan -detailed-exitcode` of dev and prod (a matrix job each). Opens or comments on one issue per environment labelled `drift`, closes it on the first clean run; an environment with an empty state is skipped. A second job runs the site smoke test per environment and does the same with an issue labelled `site` |

Both Azure workflows skip with a notice when the secrets and state variables are not set, so forks and fresh clones stay green.

### Development to publish workflow

```mermaid
flowchart TD
    A["Create a branch<br/>step-NN-short-name"] --> B["Write Terraform and docs<br/>terraform fmt, validate, test locally"]
    B --> C["Push and open a pull request"]

    C --> D["ci.yml (no Azure access)<br/>fmt, validate, terraform test,<br/>TFLint, Checkov, doc links,<br/>smoke test script tests"]
    C --> E["deploy.yml check job<br/>are Azure secrets and variables set?"]
    E -- "no (forks, new clones)" --> E2["Skip plan and apply with a notice<br/>run stays green"]
    E -- yes --> F["deploy.yml plan job<br/>OIDC login (pull request subject)<br/>terraform init with remote state<br/>terraform plan"]
    F --> G["Plan shown in the run summary"]

    D --> H{"Code review<br/>checks green and plan looks right?"}
    G --> H
    H -- "changes needed" --> B
    H -- approve --> I["Merge to main"]

    I --> J["deploy.yml on main<br/>plan -detailed-exitcode<br/>save plan as artifact"]
    J -- "no changes" --> S["site job uploads app/"]
    J -- "changes" --> L["dev apply job in the<br/>dev environment (main only)"]
    L --> O["OIDC login as environment:dev<br/>terraform apply of the saved plan only"]
    O --> S
    S --> T["smoke test the live site<br/>status, headers, 404, HTTPS"]
    T -- "dev passed" --> U["prod plan with<br/>platform.prod.tfstate"]
    U --> M{"Required reviewer approves<br/>in production?"}
    M -- reject --> N["prod not changed"]
    M -- approve --> V["OIDC login as environment:production<br/>apply, upload site, smoke test"]
    V --> P
    P["Azure matches main<br/>state versioned in blob storage"]

    P --> Q["drift.yml every day<br/>plan -detailed-exitcode"]
    Q -- "exit 0" --> Q0["Close any open drift issue"]
    Q -- "exit 2" --> Q2["Open or update the drift issue"]
    P --> R["drift.yml live site check<br/>same smoke test every day"]
    R -- pass --> R0["Close any open site issue"]
    R -- fail --> R2["Open or update the site issue,<br/>run fails"]
```

### Controls along the path

| Stage | Control | What it prevents |
|-------|---------|------------------|
| Pull request | `ci.yml` format, validate, unit tests, TFLint, Checkov, link check | Broken, untested, insecure or badly documented code reaching review |
| Pull request | Real `terraform plan` against Azure on the run page | Approving code without seeing what it will do |
| Merge | Code review | Unreviewed changes on `main` |
| Merge | `protect-main` ruleset: pull request required, the six `ci` jobs must pass (reported by GitHub Actions only), no force push or delete, no bypass (code in [github/](../github/README.md#branch-protection-on-main)) | A direct push, a red build or rewritten history reaching the branch that deploys |
| Apply | `production` environment with a required reviewer, no admin bypass | Any change reaching prod without a named person's approval |
| Apply | `dev` and `production` accept jobs from `main` only (code in [github/](../github/README.md)) | A workflow on another branch using an environment's OIDC subject to log in as the apply identity |
| Promotion | prod runs only after dev was applied and its live site passed the smoke test | A change that breaks dev reaching prod |
| Apply | Apply runs the saved plan file from the same run | Applying anything that was not in the reviewed plan. A saved plan fails if state changed after it was made |
| Apply | `concurrency` with `cancel-in-progress: false`, plus the blob lease lock | Two runs writing state at once, or an apply killed half way |
| Azure | Policy: allowed locations, no public IPs on NICs, required tags | Changes from any source (portal, CLI, pipeline) that break the rules |
| Azure | Budget alerts to subscription Owners | A forgotten paid resource running for a month |
| Azure | Activity log alerts to subscription Owners | A role granted, a guardrail removed, a vault deleted or an NSG opened without anyone noticing |
| Azure | Log volume alert at 80% of each workspace's daily cap | The cap being hit and audit logs dropped without anyone noticing |
| Azure | Defender plans pinned to Free in code | A paid Defender plan switched on by hand and billed per resource |
| After upload | Smoke test of the live site against `staticwebapp.config.json` | A deploy that leaves the site down, drops or weakens a security header, or loses the custom 404 page while the pipeline stays green |
| After apply | Daily drift check | Portal changes going unnoticed until the next unrelated plan |
| After apply | Daily live site check | A site that breaks between deploys going unnoticed |
| State | Versioning, soft delete, Entra-only auth, no public access | Lost or corrupted state, and access with a leaked account key |

## Design decisions

Each significant choice has its own record in [decisions/](decisions/README.md):

- [0001](decisions/0001-terraform-and-azurerm-4.md) Terraform with the azurerm provider
- [0002](decisions/0002-upgrade-to-azurerm-5.md) Upgrade to azurerm 5.x
- [0003](decisions/0003-naming-and-tagging.md) Naming and tagging convention
- [0004](decisions/0004-bootstrap-oidc-and-remote-state.md) Bootstrap with OIDC and remote state
- [0005](decisions/0005-deploy-pipeline.md) Plan on pull request, apply a saved plan on main behind an approval
- [0006](decisions/0006-budget-before-resources.md) A subscription budget before any billable resource
- [0007](decisions/0007-environments-with-tfvars.md) Environments via tfvars files and separate state keys
- [0008](decisions/0008-log-analytics-free-tier.md) A Log Analytics workspace per environment inside the free tier
- [0009](decisions/0009-network-module-adapted-from-hub-spoke.md) A local network module adapted from azure-hub-spoke-terraform
- [0010](decisions/0010-key-vault-rbac-and-firewall.md) Key Vault with RBAC, a deny-by-default firewall and an optional private endpoint
- [0011](decisions/0011-azure-policy-and-delegated-role-assignments.md) Azure Policy in code, and a pipeline that may grant only Key Vault roles
- [0012](decisions/0012-static-web-app-workload.md) Static Web App (Free) as the sample workload
- [0013](decisions/0013-scheduled-drift-detection.md) Daily read-only drift check
- [0014](decisions/0014-docs-as-code.md) Docs as code, with links checked in CI
- [0015](decisions/0015-activity-log-security-alerts.md) Free activity log alerts for security changes and Service Health
- [0016](decisions/0016-defender-free-tier-as-code.md) Defender for Cloud plans pinned to Free in code
- [0017](decisions/0017-post-deploy-smoke-test.md) Smoke test the live site after every deploy
- [0018](decisions/0018-daily-live-site-check.md) Run the site smoke test every day, with one self-closing issue
- [0019](decisions/0019-shared-init-composite-action.md) Share the Azure login and init steps in a local composite action
- [0020](decisions/0020-promote-dev-to-prod.md) Promote dev to prod with one reusable workflow
- [0021](decisions/0021-drift-check-every-environment.md) Drift and live site checks for every environment
- [0022](decisions/0022-github-environments-as-code.md) GitHub environments as code, one per platform environment
- [0023](decisions/0023-branch-ruleset-as-code.md) Protect main with a repository ruleset managed in code
- [0024](decisions/0024-delete-locks-on-prod.md) Delete locks on prod resource groups, managed by Terraform
- [0025](decisions/0025-log-volume-alert.md) Warn before the Log Analytics daily cap drops logs
- [0026](decisions/0026-shared-action-group-lookup.md) prod finds dev's action group by name instead of creating its own

## Lessons learned while building

- **Silent OIDC failure.** The first real plan hung at `Initializing the backend` with no error. GitHub sends an ID-based OIDC subject for newer repositories, while the federated credentials used the older name-only subject, so Entra ID rejected the token and Terraform waited. An explicit `azure/login` step now surfaces the exact error (`AADSTS700213`), and the bootstrap registers the ID-based subject. See [bootstrap troubleshooting](../bootstrap/README.md#troubleshooting).
- **Resource providers.** A new subscription is not registered for every Azure service. The first apply of the Log Analytics step failed with `MissingSubscriptionRegistration` for `Microsoft.OperationalInsights` even though the plan passed. `providers.tf` now lists every namespace the platform uses, and because Terraform's own registration did not take effect for `Microsoft.Insights`, the pipeline also registers them with the Azure CLI before `terraform init`.
- **Fields written by someone else.** The Static Web App upload writes repository metadata onto the app, which made every plan show a change. The module now ignores those two fields with `lifecycle { ignore_changes }`, and the drift check would have flagged the same thing.

## Known limits and next steps

- prod depends on dev: it is deployed only after dev passes (ADR 0020), and its log volume alert sends through dev's action group (ADR 0026). A prod in another region or subscription would need its own action group.
- Plan and apply use the same identity. A stricter setup gives plan a read-only identity (noted in ADR 0005).
- The Key Vault private endpoint is supported but off to stay free. The vault firewall still denies by default.
- Tag policies are in audit mode until Policy > Compliance shows only expected exceptions.
