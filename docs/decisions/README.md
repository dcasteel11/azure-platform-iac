# Architecture Decision Records

An ADR captures one significant decision: the context, what was decided, and the consequences. They are short, numbered and never rewritten. If a decision changes, a new ADR supersedes the old one.

## Index

| # | Title | Status |
|---|-------|--------|
| [0001](0001-terraform-and-azurerm-4.md) | Use Terraform with the azurerm 4.x provider and static checks in CI | Accepted, amended by 0002 |
| [0002](0002-upgrade-to-azurerm-5.md) | Upgrade to the azurerm 5.x provider before deploying anything | Accepted |
| [0003](0003-naming-and-tagging.md) | One naming and tagging module for every resource | Accepted |
| [0004](0004-bootstrap-oidc-and-remote-state.md) | Bootstrap OIDC and remote state with a one-time CLI script | Accepted |
| [0005](0005-deploy-pipeline.md) | Plan on pull request, apply a saved plan on main behind an approval | Accepted |
| [0006](0006-budget-before-resources.md) | A subscription budget with Owner alerts before any billable resource | Accepted |
| [0007](0007-environments-with-tfvars.md) | One root module per environment via tfvars files and separate state keys | Accepted |
| [0008](0008-log-analytics-free-tier.md) | A Log Analytics workspace per environment, capped inside the free tier | Accepted |
| [0009](0009-network-module-adapted-from-hub-spoke.md) | A local network module adapted from azure-hub-spoke-terraform | Accepted |
| [0010](0010-key-vault-rbac-and-firewall.md) | Key Vault per environment with RBAC, a deny-by-default firewall and an optional private endpoint | Accepted, amended by 0011 |
| [0011](0011-azure-policy-and-delegated-role-assignments.md) | Built-in Azure Policy assignments in code, and a pipeline that may grant only Key Vault roles | Accepted |
| [0012](0012-static-web-app-workload.md) | Static Web App (Free) as the sample workload, with content deployed by the pipeline | Accepted |
| [0013](0013-scheduled-drift-detection.md) | Daily read-only drift check that opens and closes one GitHub issue | Accepted |
| [0014](0014-docs-as-code.md) | Docs as code, with links checked in CI | Accepted |
| [0015](0015-activity-log-security-alerts.md) | Free activity log alerts for security changes and Service Health | Accepted |
| [0016](0016-defender-free-tier-as-code.md) | Defender for Cloud plans pinned to Free in code | Accepted |
| [0017](0017-post-deploy-smoke-test.md) | Smoke test the live site after every deploy | Accepted |
| [0018](0018-daily-live-site-check.md) | Run the site smoke test every day, with one self-closing issue | Accepted |
| [0019](0019-shared-init-composite-action.md) | Share the Azure login and init steps in a local composite action | Accepted |
| [0020](0020-promote-dev-to-prod.md) | Promote dev to prod with one reusable workflow | Accepted |
| [0021](0021-drift-check-every-environment.md) | Drift and live site checks for every environment | Accepted |
| [0022](0022-github-environments-as-code.md) | GitHub environments as code, one per platform environment | Accepted |
| [0023](0023-branch-ruleset-as-code.md) | Protect main with a repository ruleset managed in code | Accepted |
| [0024](0024-delete-locks-on-prod.md) | Delete locks on prod resource groups, managed by Terraform | Accepted |
| [0025](0025-log-volume-alert.md) | Warn before the Log Analytics daily cap drops logs | Accepted |
| [0026](0026-shared-action-group-lookup.md) | prod finds dev's action group by name instead of creating its own | Accepted |
| [0027](0027-checkov-blocking-gate.md) | Checkov blocks merges, with pinned checks and reasoned skips | Accepted |

## Template

```markdown
# NNNN. Title

- Status: Proposed | Accepted | Superseded by NNNN
- Date: YYYY-MM-DD

## Context
What problem or force is driving this decision?

## Decision
What we are going to do.

## Consequences
What becomes easier, what becomes harder, and any follow-up work.
```
