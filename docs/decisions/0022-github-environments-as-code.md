# 0022. GitHub environments as code, one per platform environment

- Status: Accepted
- Date: 2026-12-15

## Context

Since ADR 0020, `deploy.yml` applies dev and then prod. Both apply jobs ran in the same GitHub environment, `production`, which was created by hand (getting started, step 5) with one rule: a required reviewer. That had three problems:

- **Two approvals per merge, for the same rule.** dev and prod could not have different protection, so either both waited for a person or neither did.
- **No branch rule.** Entra ID trusts the OIDC subject `environment:production` for the apply identity. GitHub environments accept jobs from any branch unless a deployment branch rule says otherwise, so a workflow edited on a feature branch could ask for `production`. The required reviewer was the only thing in the way, and a reviewer who expects a prod apply can approve the wrong run.
- **Settings outside review.** Who may approve prod lived only in the GitHub settings page, with no history and no pull request.

Options considered:

- **Document the settings and keep clicking.** No code to maintain, but no history, and easy to get subtly wrong (for example, forgetting the branch rule).
- **Let the pipeline manage GitHub settings.** It would need a GitHub admin token as a secret, which is exactly the kind of long-lived credential the OIDC design avoids, and it would let a pull request change its own gate.
- **A small separate Terraform root, run by the repo owner.** Readable, testable and reviewable, and the only credential is the owner's own short-lived GitHub CLI login on their computer.

## Decision

- New root `github/` with the `integrations/github` provider (`~> 6.0`), separate from the Azure root, with local state. It manages two environments:
  - `dev`: deployments only from `main`, no required reviewer by default (`dev_reviewers` can add one).
  - `production`: deployments only from `main`, 1 to 6 required reviewers, optional wait timer.
  - Both: `can_admins_bypass = false`.
- `deploy.yml` passes `github-environment: dev` to the dev call and `production` to the prod call of `terraform-environment.yml`.
- The bootstrap creates one federated credential per GitHub environment (`GITHUB_ENVIRONMENTS`, default `dev production`), so it now adds `env-dev`. Running it again on an existing setup only adds the new credential.
- CI validates and tests `github/` with a mock provider, next to the module tests.

## Consequences

- A merge to `main` now applies dev without waiting. prod still needs a named person, and still only starts after every dev job (apply, site upload, smoke test) passed. To get the old behaviour, set `dev_reviewers`.
- A workflow on any branch other than `main` can no longer start a job in either environment, so the environment subjects in Entra ID can only be used from `main`.
- An existing setup must run the bootstrap again (for `env-dev`) before the next deploy on `main`, or the dev apply fails at login with *no matching federated identity record*. Until `github/` is applied, GitHub creates `dev` automatically on first use with no rules, which is the same as the default here minus the branch rule.
- Changing who approves prod is now a pull request plus a local `terraform apply` by the repo owner. Forgetting the apply leaves GitHub out of step with the code. A future drift check could plan `github/` read-only, but it would need a GitHub token in the pipeline, which this ADR avoids on purpose.
- Branch protection on `main` is not managed yet. It would fit in the same root later. (Done in [ADR 0023](0023-branch-ruleset-as-code.md).)
