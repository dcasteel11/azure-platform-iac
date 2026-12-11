# Roadmap

The platform is built one step at a time. Each step is a working, validated change.

- [x] **1. Repo scaffold** - README, ROADMAP, docs/ folder, .gitignore, version pins (azurerm ~> 5.0, see ADR 0002), CI (fmt, validate, TFLint, Checkov soft fail), Dependabot, first ADRs
- [x] **2. Naming and tagging module** - locals-based naming convention, required tags, `terraform test` unit tests run in CI (see ADR 0003)
- [x] **3. Bootstrap: OIDC identity and remote state** - one-time Cloud Shell script that creates the GitHub OIDC identity (federated credentials, no secrets) and a versioned state storage account; why remote state and locking matter (see [bootstrap/](bootstrap/) and ADR 0004)
- [x] **4. Deploy pipeline** - plan on pull request, apply a saved plan on main behind a GitHub environment approval; skips cleanly when Azure secrets are not set (see [deploy.yml](.github/workflows/deploy.yml) and ADR 0005)
- [x] **5. Budget and cost alert** - subscription consumption budget with actual and forecast email alerts to Owners, in place before any billable resources; mock-provider unit tests (see [modules/budget](modules/budget/) and ADR 0006)
- [x] **6. Resource groups per environment** - dev and prod tfvars with separate state keys, `core` and `app` resource groups per environment named by the naming module; mock-provider unit tests (see [environments/](environments/), [modules/resource-groups](modules/resource-groups/) and ADR 0007)
- [x] **7. Log Analytics workspace** - one workspace per environment, 30 day retention and a daily cap inside the free 5 GB, subscription activity log and workspace audit diagnostic settings; mock-provider unit tests (see [modules/log-analytics](modules/log-analytics/) and ADR 0008)
- [x] **8. Networking** - hub VNet in `core`, app spoke VNet in `app`, an NSG on every subnet, two-way peering, NSG logs to Log Analytics, no default outbound access; adapted from [azure-hub-spoke-terraform](https://github.com/dcasteel11/azure-hub-spoke-terraform) as a local module because of its azurerm 4.x pin; mock-provider unit tests (see [modules/network](modules/network/) and ADR 0009)
- [x] **9. Key Vault** - one vault per environment in `core` with Azure RBAC (no access policies), firewall deny by default, soft delete (prod: 30 days and purge protection), audit log to Log Analytics, optional private endpoint in the hub with private DNS; name suffix from a hash of the subscription ID; mock-provider unit tests (see [modules/key-vault](modules/key-vault/) and ADR 0010)
- [x] **10. Azure Policy and pipeline roles** - built-in assignments on the subscription: allowed locations (resources and resource groups), deny public IPs on NICs, the five required tags (audit first, then enforce); the bootstrap gives the pipeline Resource Policy Contributor and Role Based Access Control Administrator with a condition that only allows Key Vault roles, so Key Vault access is granted in code through `key_vault_role_assignments` (the `KEY_VAULT_ROLE_ASSIGNMENTS` repository variable); mock-provider unit tests (see [modules/policy](modules/policy/) and ADR 0011)
- [x] **11. Free-tier workload** - Static Web App on the Free plan in the `app` resource group (eastus2, added to the allowed locations policy); the pipeline's `site` job uploads [app/](app/) with a deployment token read at deploy time through OIDC; security headers in `staticwebapp.config.json`; mock-provider unit tests (see [modules/static-web-app](modules/static-web-app/) and ADR 0012)
- [x] **12. Drift detection** - daily read-only `terraform plan -detailed-exitcode` of dev with the deploy pipeline's login, state and inputs; on drift opens (or comments on) one issue labelled `drift` that separates changes made outside Terraform from planned changes, using resource addresses only; the first clean run closes it (see [drift.yml](.github/workflows/drift.yml) and ADR 0013)
- [x] **13. Documentation** - [architecture](docs/architecture.md) with Mermaid diagrams of the resources, identity and pipelines; [runbook](docs/runbook.md) for deploy, rollback, alerts, stuck locks and destroy; [getting started](docs/getting-started.md) from a new free account to a first deploy; ADR 0014; a `docs links` CI job that fails on broken relative links and anchors (see [docs/](docs/README.md))

## Extensions

- [x] **14. Security and Service Health alerts** - one action group that emails subscription Owners (extra addresses from `BUDGET_ALERT_EMAILS`), free activity log alerts on role assignment changes, policy assignment deletes and exemptions, Key Vault deletes and NSG rule changes, and a Service Health alert for incidents, required actions and security advisories; owned by dev; mock-provider unit tests (see [modules/alerts](modules/alerts/) and ADR 0015)
- [x] **15. Defender for Cloud, free tier** - every Defender plan written in code on the Free tier (secure score and recommendations at no cost), so a paid plan switched on by hand is drift and is reverted by the next apply; a `Standard` plan needs `allow_paid_plans = true` as well; new `defender-plan-write` alert; `Microsoft.Security` registered; owned by dev; mock-provider unit tests (see [modules/defender](modules/defender/) and ADR 0016)
- [x] **16. Post-deploy smoke test** - after every site upload, `scripts/smoke-test.sh` checks the live site: home page 200, every header in `staticwebapp.config.json` with its exact value, the custom 404 page and the HTTP to HTTPS redirect, with about two minutes of retries and a result table on the run page; CI lints it with shellcheck and tests it against a local fake site that must make it fail on each kind of breakage (see [scripts/](scripts/README.md) and ADR 0017)
- [x] **17. Daily live site check** - a `live site check` job in the daily drift workflow reads the site URL from state and runs the same smoke test (3 rounds, 20 seconds apart); a failure opens or comments on one issue labelled `site` with the result table and fails the run, the first passing check closes it; independent of the drift job so a failed plan cannot hide a broken site (see [drift.yml](.github/workflows/drift.yml) and ADR 0018)
- [x] **18. Shared init action** - the Terraform install, OIDC login, state access check, provider registration and `terraform init` steps of all five Azure jobs in deploy.yml and drift.yml move into one local composite action with two switches (`check-state-access`, `register-providers`); provider list in one `PROVIDER_NAMESPACES` value; new `workflow lint` CI job runs actionlint, which also checks the inputs passed to the action; Dependabot scans the action folder (see [terraform-azure-init](.github/actions/terraform-azure-init/README.md) and ADR 0019)
- [x] **19. Promote dev to prod** - plan, apply and site upload for one environment move into the reusable workflow [terraform-environment.yml](.github/workflows/terraform-environment.yml); `deploy.yml` calls it for dev, then for prod only when every dev job passed (apply, site upload and smoke test); both plans on pull requests; plan artifacts per environment; Log Analytics caps split (dev 0.10, prod 0.05 GB a day) because the free 5 GB is per billing account (see ADR 0020)

## Later

The roadmap is complete. Extensions, roughly in order:


- Converge with azure-hub-spoke-terraform: widen its azurerm range to 5.x, accept existing resource groups and names, tag a release, then use it as the module source here with `moved` blocks (see ADR 0009)
- Add prod to the drift check and the daily live site check as a matrix entry, with the environment in the issue title
- A separate `prod` GitHub environment (second federated credential in the bootstrap) with its own reviewers or a wait timer
- Delete locks on prod resource groups (needs a role beyond Contributor for the pipeline)
- Private endpoints: turn on the Key Vault one (already supported by the module) and add an Azure Monitor Private Link Scope for the workspace
- Log volume alert on the workspace before the daily cap is hit (can reuse the action group from step 14)
- Entra groups and RBAC as code
- Turn on tag enforcement (`policy_require_tags_enforced = true`) once Policy > Compliance shows only expected exceptions, and move the assignments into one initiative if the rule list grows
- Module tests with `terraform test` for every new module (naming, budget, resource-groups, log-analytics, network, key-vault, policy, static-web-app, alerts and defender already have them)
- Scheduled online link check for external URLs in the docs (CI checks internal links only, see ADR 0014)
- Custom domain for the Static Web App (free managed certificate), added to the smoke test
- Share the "open, comment on or close one issue" steps of drift.yml (used by the drift and site jobs) in a second composite action, and the `check` job in a reusable workflow
- Budget action group that runs automation (for example, shut down dev resources) at 100%
