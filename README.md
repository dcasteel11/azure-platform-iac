# azure-platform-iac

[![ci](https://github.com/dcasteel11/azure-platform-iac/actions/workflows/ci.yml/badge.svg)](https://github.com/dcasteel11/azure-platform-iac/actions/workflows/ci.yml)

A small Azure platform built step by step with Terraform and GitHub Actions: landing zone, networking, security, policy and CI/CD.

It is sized for an **Azure free account**. Every component uses free-tier or very low-cost services, and nothing in the repo holds credentials, subscription IDs or tenant IDs.

## Status

The platform grows one step at a time. See [ROADMAP.md](ROADMAP.md) for what is done and what comes next.

| Area | State |
|------|-------|
| Repo scaffold and CI | Done |
| Naming and tagging | Done |
| OIDC bootstrap and remote state | Done |
| Deploy pipeline | Done |
| Budget alert | Done |
| Environments (dev, prod) and resource groups | Done |
| Logging (Log Analytics, activity log) | Done |
| Networking (hub and spoke, NSGs) | Done |
| Key Vault (RBAC, firewall, audit log) | Done |
| Azure Policy (locations, tags, no public NIC IPs) | Done |
| Sample workload (Static Web App, Free plan) | Done |
| Drift detection (daily plan, issue on drift) | Done |
| Documentation (architecture, runbook, getting started, ADRs) | Done |
| Security and Service Health alerts (extension) | Done |
| Defender for Cloud plans pinned to Free (extension) | Done |
| Post-deploy smoke test of the site (extension) | Done |
| Daily live site check with a self-closing issue (extension) | Done |
| Shared login and init steps for all pipeline jobs (extension) | Done |
| Promote dev to prod in the deploy pipeline (extension) | Done |
| Delete locks on prod resource groups (extension) | Done |
| Log volume alert before the daily cap (extension) | Done |
| Log volume alert in prod through dev's action group (extension) | Done |
| Checkov as a blocking security gate (extension) | Done |

## Repository layout

```text
.
├── .github/
│   ├── actions/terraform-azure-init/ # shared install, OIDC login and init for every Azure job
│   ├── workflows/ci.yml   # fmt, validate, test, TFLint, Checkov, doc links, actionlint on every push and PR
│   ├── workflows/deploy.yml # plan dev and prod on PR; on main promote dev, then prod (OIDC, no secrets)
│   ├── workflows/terraform-environment.yml # reusable: plan, approved apply, site upload for one environment
│   ├── workflows/drift.yml  # daily: read-only plan and live site check of dev and prod, one issue per check and environment
│   ├── tools/requirements.txt # pinned Checkov version for CI and local runs
│   └── dependabot.yml     # weekly updates for Actions, the azurerm provider and Checkov
├── .checkov.yaml          # Checkov settings, read by CI and by a local `checkov`
├── bootstrap/             # one-time script: state storage and GitHub OIDC identity
├── github/                # GitHub environments and main branch ruleset as code, run by hand, unit tests
├── app/                   # sample site uploaded to the Static Web App by the pipeline
├── scripts/               # smoke-test.sh (checks the live site after deploy and daily) and its tests
├── environments/          # dev.tfvars and prod.tfvars, one state key each
├── docs/                  # architecture, runbook, getting started, ADRs
│   ├── getting-started.md # free account to first deploy
│   ├── architecture.md    # Mermaid diagrams of resources, identity, pipelines
│   ├── runbook.md         # deploy, rollback, alerts, destroy
│   └── decisions/         # Architecture Decision Records
├── modules/
│   ├── naming/            # naming convention, required tags, unit tests
│   ├── resource-groups/   # resource groups per purpose, unit tests
│   ├── log-analytics/     # workspace, activity log and audit diagnostics, unit tests
│   ├── network/           # hub and spoke VNets, NSG per subnet, peering, unit tests
│   ├── key-vault/         # Key Vault with RBAC, firewall, audit log, optional private endpoint, unit tests
│   ├── policy/            # built-in Azure Policy assignments on the subscription, unit tests
│   ├── static-web-app/    # Static Web App (Free) for the sample workload, unit tests
│   ├── alerts/            # action group, security and Service Health activity log alerts, unit tests
│   ├── defender/          # Defender for Cloud plans pinned to the Free tier, unit tests
│   ├── resource-locks/    # CanNotDelete locks on resource groups (prod), unit tests
│   └── budget/            # subscription budget with email alerts, unit tests
├── backend.tf             # remote state in Azure Blob Storage (partial config)
├── main.tf                # root module that composes the platform
├── variables.tf           # root inputs (dev defaults)
├── outputs.tf             # generated names and tags
├── providers.tf           # azurerm provider (no IDs or secrets in code)
├── versions.tf            # Terraform >= 1.9, azurerm ~> 5.0
├── .tflint.hcl            # lint rules (terraform + azurerm rulesets)
└── ROADMAP.md
```

Each module under `modules/` has its own README.

## Quick start (no Azure account needed)

```bash
git clone https://github.com/dcasteel11/azure-platform-iac.git
cd azure-platform-iac
terraform fmt -check -recursive
terraform init -backend=false
terraform validate

# unit tests for the naming module
terraform -chdir=modules/naming init -backend=false
terraform -chdir=modules/naming test

# unit tests for the budget module (mock provider, no Azure needed)
terraform -chdir=modules/budget init -backend=false
terraform -chdir=modules/budget test

# unit tests for the resource-groups module (mock provider)
terraform -chdir=modules/resource-groups init -backend=false
terraform -chdir=modules/resource-groups test

# unit tests for the log-analytics module (mock provider)
terraform -chdir=modules/log-analytics init -backend=false
terraform -chdir=modules/log-analytics test

# unit tests for the network module (mock provider)
terraform -chdir=modules/network init -backend=false
terraform -chdir=modules/network test

# unit tests for the key-vault module (mock provider)
terraform -chdir=modules/key-vault init -backend=false
terraform -chdir=modules/key-vault test

# unit tests for the policy module (mock provider)
terraform -chdir=modules/policy init -backend=false
terraform -chdir=modules/policy test

# unit tests for the static-web-app module (mock provider)
terraform -chdir=modules/static-web-app init -backend=false
terraform -chdir=modules/static-web-app test

# unit tests for the alerts module (mock provider)
terraform -chdir=modules/alerts init -backend=false
terraform -chdir=modules/alerts test

# unit tests for the defender module (mock provider)
terraform -chdir=modules/defender init -backend=false
terraform -chdir=modules/defender test

# GitHub environments root (mock GitHub provider, no token needed)
terraform -chdir=github init -backend=false
terraform -chdir=github test
```

To deploy to your own Azure subscription, follow [docs/getting-started.md](docs/getting-started.md): free account, one-time [bootstrap](bootstrap/README.md), GitHub secrets, approval gate, first deploy.

## Documentation

| Doc | Use it to |
|-----|-----------|
| [Getting started](docs/getting-started.md) | Deploy the platform into your own subscription |
| [Architecture](docs/architecture.md) | See what is deployed and how it connects (Mermaid diagrams) |
| [Runbook](docs/runbook.md) | Deploy, roll back, respond to alerts, destroy |
| [Decisions](docs/decisions/README.md) | Read why each choice was made (ADRs) |

## CI checks

| Check | What it catches | Blocks merge |
|-------|-----------------|--------------|
| `terraform fmt -check` | Unformatted code | Yes |
| `terraform validate` | Syntax, type and reference errors | Yes |
| `terraform test` | Module behaviour (names, tags, budget alerts, validation rules) | Yes |
| TFLint | Unused code, deprecated syntax, invalid Azure SKUs | Yes |
| Checkov (pinned, settings in [.checkov.yaml](.checkov.yaml)) | Security misconfigurations in Terraform and workflows; results also in Security > Code scanning. Accepted findings are skipped in code with a reason ([ADR 0027](docs/decisions/0027-checkov-blocking-gate.md)) | Yes |
| lychee (offline) | Broken relative links and `#anchors` in Markdown | Yes |
| shellcheck and smoke test tests | Shell mistakes in `scripts/`; a smoke test that would not notice a broken site | Yes |
| actionlint | Workflow syntax and expressions, shell in `run:` blocks, inputs passed to the shared init action | Yes |

## Deploy pipeline

`deploy.yml` runs `terraform plan` for dev and prod on every pull request and shows both on the run page. On `main` it promotes the change: dev is planned, applied from that exact saved plan in the `dev` GitHub environment, and its site is uploaded and smoke tested; only if all of that passed does prod go through the same steps, waiting for a required reviewer in the `production` environment. Both environments only accept runs from `main`, and `main` itself only changes through a pull request whose CI checks passed (the `protect-main` ruleset, no bypass). Both sets of rules are code in [github/](github/README.md) ([ADR 0022](docs/decisions/0022-github-environments-as-code.md), [ADR 0023](docs/decisions/0023-branch-ruleset-as-code.md)). Both environments use one reusable workflow, [terraform-environment.yml](.github/workflows/terraform-environment.yml), so they cannot drift apart. Login uses OIDC, so no client secret exists. Until the bootstrap values are added as secrets and variables, plan and apply skip with a notice. Every job that talks to Azure starts with the same [terraform-azure-init](.github/actions/terraform-azure-init/README.md) composite action (install, OIDC login, init), so the setup is written once. See [ADR 0005](docs/decisions/0005-deploy-pipeline.md), [ADR 0019](docs/decisions/0019-shared-init-composite-action.md) and [ADR 0020](docs/decisions/0020-promote-dev-to-prod.md).

## Cost guardrail

Before anything billable is deployed, [modules/budget](modules/budget/) puts a monthly budget on the subscription (default $10) that emails subscription Owners at 50% and 80% of actual spend and when Azure forecasts 100%. Budgets are free. Add extra recipients with the optional `BUDGET_ALERT_EMAILS` secret. See [ADR 0006](docs/decisions/0006-budget-before-resources.md).

## Environments

Dev and prod run the same Terraform code. Only the values in [environments/](environments/) and the state key differ, so a dev change can never touch prod state. Each environment gets a `core` resource group for shared platform services and an `app` resource group for the workload, for example `rg-plat-core-dev-eus-001`. The pipeline deploys dev first and promotes the same commit to prod only after dev passed (see [ADR 0020](docs/decisions/0020-promote-dev-to-prod.md)). See [ADR 0007](docs/decisions/0007-environments-with-tfvars.md).

## Logging

Each environment has a Log Analytics workspace in its `core` resource group, for example `log-plat-dev-eus-001`, built by [modules/log-analytics](modules/log-analytics/). It keeps 30 days of data and has a daily ingestion cap (dev 0.10 GB, prod 0.05 GB). The free 5 GB a month is shared by the billing account, so the two caps together keep a month inside it. The subscription activity log (every create, change and delete) is sent to the dev workspace, and the workspace logs who queried it. Later steps send their diagnostics to the same place. See [ADR 0008](docs/decisions/0008-log-analytics-free-tier.md).

## Networking

Each environment has a small hub-and-spoke network built by [modules/network](modules/network/): a hub VNet in the `core` group for shared services (for example `vnet-plat-hub-dev-eus-001`, `10.10.0.0/24`) and an `app` spoke VNet in the `app` group (`10.11.0.0/24`), peered both ways. Every subnet has its own NSG, which by default denies inbound traffic from the internet, and no subnet has implicit outbound internet access. NSG logs go to the environment's workspace. prod uses `10.20` and `10.21` so the ranges never overlap. VNets, subnets and NSGs are free. See [ADR 0009](docs/decisions/0009-network-module-adapted-from-hub-spoke.md).

## Secrets

Each environment has a Key Vault in its `core` group, built by [modules/key-vault](modules/key-vault/), for example `kv-plat-dev-eus<suffix>` (the suffix is 4 characters from a hash of the subscription ID, because vault names are global). Access uses Azure RBAC role assignments, not access policies, and the vault firewall denies every network that is not explicitly allowed. Every secret operation is logged to the workspace. prod keeps deleted secrets for 30 days with purge protection. A private endpoint in the hub is supported but off, because it costs about $8 a month. See [ADR 0010](docs/decisions/0010-key-vault-rbac-and-firewall.md).

## Guardrails (Azure Policy)

[modules/policy](modules/policy/) assigns Microsoft's built-in policies to the subscription, so the rules hold for every request, including ones made in the portal: resources and resource groups only in the platform's region, no public IPs on network interfaces, and the five required tags. Tag rules start in audit mode (they report, they do not block) because Azure creates a few untagged resources itself; turn on `policy_require_tags_enforced` once Policy > Compliance is clean. The pipeline gets Resource Policy Contributor, and Role Based Access Control Administrator limited by a condition to Key Vault roles, so Key Vault access is also granted in code. Assignments are free. See [ADR 0011](docs/decisions/0011-azure-policy-and-delegated-role-assignments.md).

## Sample workload

A static site in [app/](app/) runs on an Azure Static Web App on the Free plan ($0), created by [modules/static-web-app](modules/static-web-app/) in each environment's `app` resource group. Terraform creates the app; after an approved apply (or when there was nothing to apply), the pipeline's `site` job reads the deployment token from Azure through OIDC and uploads the site. Security headers are set in `app/staticwebapp.config.json`. `terraform output static_web_app_url` prints the URL. See [ADR 0012](docs/decisions/0012-static-web-app-workload.md).

After every upload, [scripts/smoke-test.sh](scripts/README.md) checks the live site: the home page answers 200, every header in the config is there with its exact value, a missing page gets the custom 404, and HTTP redirects to HTTPS. If a check still fails after about two minutes of retries, the `deploy site` job fails with a result table on the run page. See [ADR 0017](docs/decisions/0017-post-deploy-smoke-test.md).

The same smoke test also runs every day in the `live site check` job of [drift.yml](.github/workflows/drift.yml), so a site that breaks between deploys (a header changed in the portal, the app deleted, a platform change) is found within a day. A failure opens one issue labelled `site` (or comments on the open one) with the result table, and the next passing check closes it. See [ADR 0018](docs/decisions/0018-daily-live-site-check.md).

## Drift detection

Drift is when Azure no longer matches the code, usually because someone changed a resource in the portal. [drift.yml](.github/workflows/drift.yml) runs `terraform plan -detailed-exitcode` for dev and prod (one matrix job each) every day at 07:23 UTC (or on demand from the Actions tab) with the same login, state and inputs as the deploy pipeline. It never applies. Exit code 2 means drift: the job opens an issue labelled `drift` for that environment (for example "Drift detected in prod") that lists what changed outside Terraform and what the next apply would do, or comments on that environment's issue if one is open. The first clean run of that environment closes it. An environment that has never been applied is skipped with a notice. The issue shows resource addresses only, because the repo is public; the full plan stays in the run log, where GitHub masks the secrets. See [ADR 0013](docs/decisions/0013-scheduled-drift-detection.md) and [ADR 0021](docs/decisions/0021-drift-check-every-environment.md).

## Security alerts

[modules/alerts](modules/alerts/) emails subscription Owners within minutes when a role is granted or removed, a policy assignment is deleted or exempted, a Key Vault is deleted, an NSG rule changes, or a resource lock is removed, and when Azure Service Health reports an outage, a security advisory or an action you must take. The rules are activity log alerts on the whole subscription, so they also catch changes made in the portal and on resources Terraform does not manage, which the daily drift check cannot see. dev owns them, like the budget. Activity log alerts are free, and so are the first 1,000 emails a month. See [ADR 0015](docs/decisions/0015-activity-log-security-alerts.md).

## Log volume alert

Each Log Analytics workspace has a daily cap that keeps the month inside the free 5 GB, but Azure drops logs without telling anyone once it is reached. In each environment, a log search alert in [modules/log-analytics](modules/log-analytics/) checks the last 24 hours of billable data every hour and emails subscription Owners above 80% of the cap. It is the only alert here that costs money, about $0.50 a month per environment, and `log_volume_alert_enabled = false` turns it off. prod does not create a second action group: it finds dev's by name with a read-only search (`alerts_owner_environment = "dev"`), so dev stays the only owner and no resource ID is written in a tfvars file. If dev's action group is not there yet, the prod plan warns and leaves the alert out instead of failing. See [ADR 0025](docs/decisions/0025-log-volume-alert.md) and [ADR 0026](docs/decisions/0026-shared-action-group-lookup.md).

## Defender for Cloud

Defender for Cloud's free tier gives a secure score and security recommendations at no cost; its paid plans are billed per resource and can be switched on by anyone with Contributor. [modules/defender](modules/defender/) writes every plan into code on the Free tier, so a paid plan turned on in the portal shows up in the daily drift issue, sends a `defender-plan-write` alert email, and is set back to Free by the next approved apply. Choosing a paid plan on purpose takes two changes in one pull request: the plan's tier and `allow_paid_plans = true`. dev owns the plans. See [ADR 0016](docs/decisions/0016-defender-free-tier-as-code.md).

## Delete locks

prod's `core` and `app` resource groups each carry a `CanNotDelete` lock from [modules/resource-locks](modules/resource-locks/), so nothing in prod can be deleted in the portal, by the CLI or with a leaked Contributor token until someone removes the lock, which Contributor cannot do. Removing one sends a `resource-lock-delete` alert email. The pipeline gets a small custom role from the bootstrap with only the three lock actions, instead of Owner. Terraform creates the locks after everything else and removes them first on destroy. A planned prod change that deletes or replaces a resource needs the lock lifted first ([runbook](docs/runbook.md#change-something-a-lock-protects)). dev is not locked. Locks are free. See [ADR 0024](docs/decisions/0024-delete-locks-on-prod.md).

## Naming and tags

Every resource gets its name and tags from [modules/naming](modules/naming/), for example `rg-plat-dev-eus-001`, and carries the tags `environment`, `workload`, `owner`, `cost-center` and `managed-by`. See [ADR 0003](docs/decisions/0003-naming-and-tagging.md).

## Design principles

- **Everything as code**: infrastructure, policy, pipelines and docs live in this repo.
- **No secrets in Git**: identity comes from environment variables locally and OIDC in CI; state storage uses Entra ID auth with shared keys turned off.
- **Small and cheap**: free-tier services first; cost guardrails are part of the roadmap.
- **Decisions are written down**: see [docs/decisions](docs/decisions/).

## Related repos

- [azure-hub-spoke-terraform](https://github.com/dcasteel11/azure-hub-spoke-terraform) - hub-and-spoke network module; [modules/network](modules/network/) is adapted from it (see ADR 0009).
- [devsecops-pipeline-templates](https://github.com/dcasteel11/devsecops-pipeline-templates) - reusable security gates for GitHub Actions and Azure DevOps.

## License

[MIT](LICENSE)
