# 0021. Drift and live site checks for every environment

- Status: Accepted
- Date: 2026-12-14

## Context

Since ADR 0020 the deploy pipeline applies prod as well as dev, but the daily checks in `drift.yml` (ADR 0013 and ADR 0018) still only looked at dev. A portal change in prod, or a broken prod site, would go unnoticed until the next deploy happened to plan over it. prod is the environment where that matters most.

Two details made this more than adding a line:

- Both jobs found "their" issue by label alone (`drift` or `site`) and closed every open issue with that label on a clean run. With two environments, a clean dev run would close prod's drift issue.
- prod is only applied after dev passed, so for a while (and in any fork that never promoted) prod's state is empty. A plan of an empty state lists every resource as `create`, which would open a drift issue that is not drift.

Options considered:

- **Copy the drift and site jobs for prod.** About 200 more lines to keep identical by hand, the copy that ADR 0019 and ADR 0020 removed.
- **Call `drift.yml` logic as a reusable workflow, once per environment.** Works, but nothing here needs an order between environments (unlike promotion in ADR 0020), so it adds a file for no gain.
- **A matrix over `[dev, prod]` on both jobs.** One definition, the legs run side by side, and a matrix is the natural fit for "the same independent check for each item".

## Decision

- Both jobs in `drift.yml` get `strategy.matrix.environment: [dev, prod]` with `fail-fast: false`, so one environment's failure never cancels the other's check.
- The tfvars file, state key and environment name move from the workflow `env` to each job's `env`, built from the matrix with the same pattern as `terraform-environment.yml`. The workflow `env` cannot read the matrix.
- Each environment has its own issue, found by its exact title: `Drift detected in <env>` and `Live site check failed in <env>`. These are the titles the workflow already used for dev, so an issue opened before this change is still found and closed. A clean run closes only its own environment's issue.
- A new `check state` step runs `terraform state list` before the plan. An empty state skips the plan with a notice ("not deployed yet"); an error reading the state still fails the job. The site job already skipped when there was no site URL in state.
- Job names include the environment, for example `terraform drift check (prod)`.

## Consequences

- prod is checked every day for drift and for a working site, with its own self-closing issues, at no extra cost (two more short jobs on free GitHub-hosted runners, read-only calls to Azure).
- A new environment is one more matrix entry, as long as it has `environments/<name>.tfvars` and the state key `platform.<name>.tfstate`.
- Up to four issues can be open at once (drift and site for each environment). That is intended: they need different fixes.
- Renaming an issue by hand breaks the title match, and the next failing run opens a new one. The old one can be closed by hand.
- A label per environment (for example `env: prod`) would make the issue list easier to filter. Left out for now, since the title already says it.
