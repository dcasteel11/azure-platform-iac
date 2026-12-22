# 0020. Promote dev to prod with one reusable workflow

- Status: Accepted
- Date: 2026-12-11

## Context

Since step 4 the deploy pipeline only deployed dev. prod had its own tfvars file and state key (ADR 0007), but it was applied by hand from a laptop or Cloud Shell, so nothing guaranteed that prod ran the same reviewed commit as dev, or that dev had worked before prod changed. A hand-run prod apply also uses a person's login instead of the pipeline's narrow OIDC identity (ADR 0004, ADR 0011).

A second issue appeared while planning this: the free 5 GB of Log Analytics ingestion a month belongs to the billing account, not to each workspace. dev and prod both used the 0.15 GB daily cap, so with both deployed the caps together allowed about 9 GB a month.

Options considered:

- **Copy the plan, apply and site jobs for prod in `deploy.yml`.** Easy to read, but about 150 more lines that must be kept identical by hand. The kind of copy ADR 0019 just removed.
- **A matrix over `[dev, prod]`.** One job definition, but matrix legs run in parallel (or in an order that is not a dependency), and a matrix job has one set of outputs, so "prod only after dev's smoke test passed" cannot be written cleanly.
- **A reusable workflow called twice.** The plan, apply and site jobs for one environment live in `terraform-environment.yml` (`on: workflow_call`). `deploy.yml` calls it for dev, then for prod with `needs: dev`. ADR 0019 turned this option down for login and init because it shares whole jobs, not steps. Here sharing whole jobs is exactly what is wanted.

## Decision

- Move the plan, apply and site jobs into `.github/workflows/terraform-environment.yml` with three inputs: `environment` (picks `environments/<name>.tfvars` and `platform.<name>.tfstate`), `deploy` (apply and upload, true only on `main`) and `github-environment` (the approval gate, default `production`).
- `deploy.yml` keeps the `check` job and calls the workflow twice: `dev`, then `prod` with `needs: [check, dev]`. GitHub skips `prod` unless every dev job succeeded or was skipped on purpose, so a failed plan, a rejected or failed apply, or a failed smoke test in dev stops the promotion.
- On pull requests both environments are planned and both plans are shown in the run summary. Nothing is applied.
- On `main` prod is planned after dev finished, so prod's plan is made against prod's state at promotion time, and is then applied from that saved plan after its own approval.
- Both applies use the existing `production` GitHub environment, so the bootstrap's federated credentials still match and nothing has to be re-run in Azure. Calling a reusable workflow does not change the OIDC subject.
- Plan artifacts are named `tfplan-<environment>` so the two plans in one run can never be mixed up.
- Log Analytics caps are split: dev 0.10 GB a day (it also holds the subscription activity log), prod 0.05 GB a day. Together 0.15 GB a day, about 4.6 GB in a 31 day month.

## Consequences

- dev and prod go through the same code path with the same identity, and prod only ever receives a commit that dev has already run successfully, including the live site smoke test.
- Every merge to `main` now asks for two approvals when both environments have changes. Changes that only touch docs or `app/` still need none (apply is skipped when the plan has no changes), but the site is uploaded to both apps.
- Check names change from `deploy / terraform plan` to `deploy / dev / terraform plan` and `deploy / prod / terraform plan`. A branch protection rule that requires the old name must be updated.
- The first run on `main` after this merges creates all of prod (resource groups, workspace, network, Key Vault, a second Free Static Web App). prod's Key Vault has purge protection, so it cannot be fully deleted for 30 days after a destroy.
- The daily drift check still covers dev only. Adding prod is a follow-up: a matrix entry in `drift.yml` with an environment name in the issue title. Done in ADR 0021.
- A separate `prod` GitHub environment (for example with a wait timer or a different reviewer) needs a second federated credential from the bootstrap. Pass it as `github-environment: prod` once it exists.
