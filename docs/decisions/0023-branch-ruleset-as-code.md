# 0023. Protect main with a repository ruleset managed in code

- Status: Accepted
- Date: 2026-12-16

## Context

`main` is the branch that deploys. Since ADR 0022 the `dev` and `production` environments only accept jobs from `main`, and a merge to `main` applies dev straight away. But nothing stopped a change from reaching `main` without a pull request: the repo owner (or any token with write access) could push directly, force push over history, or merge a pull request with a red CI build. The environment rules protect the deploy; nothing protected the branch the deploy trusts.

Options considered:

- **Classic branch protection rule** (`github_branch_protection`). Well known, but GitHub is adding new features to rulesets instead, the bypass behaviour is spread over several settings, and only one rule can match a branch.
- **Repository ruleset by hand** in Settings > Rules. Works, but has the same problem ADR 0022 solved for environments: no history and no review.
- **Repository ruleset in the existing `github/` root.** Same credential (the owner's own GitHub CLI login), same review path, unit tested with the same mock provider.

Also considered and left out:

- **Required approvals of 1.** GitHub never lets an author approve their own pull request, so on a personal repo this would block every merge. The rule is a variable, ready for a second reviewer.
- **Requiring the deploy plan jobs.** Before Azure is connected (and on forks) they only print a notice, and the plan itself is reviewed on the run page, so requiring them adds a dependency on Azure without adding a check.
- **Linear history.** The history so far uses merge commits; requiring linear history would change how every pull request is merged for little gain here.
- **Signed commits.** Worth adding later, but it needs a signing key set up on every machine that commits, including automation.

## Decision

- New `github_repository_ruleset.main` (`protect-main`) in [github/branch-protection.tf](../../github/branch-protection.tf), targeting `refs/heads/<deployment_branch>`, so the branch that may deploy is always the branch that is protected.
- Rules: pull request required (`required_approvals`, default 0, stale approvals dismissed, review threads must be resolved), required status checks (the six `ci.yml` jobs, `integration_id = 15368` so only GitHub Actions can report them, not strict by default), deletion and force push blocked.
- No bypass actors. Break glass is `ruleset_enforcement = "disabled"` applied from this root.
- A precondition reads `.github/workflows/ci.yml` with `yamldecode(file(...))` and fails the plan if a required check is not a job name there. A unit test runs it against the real file.

## Consequences

- Every change to `main`, including the owner's and Dependabot's, goes through a pull request with green CI. Direct pushes are refused with `GH013: Repository rule violations found`.
- Renaming a CI job now also means updating `required_status_checks`. The unit test makes the pull request that renames the job fail until both change, instead of leaving every later pull request stuck on *Expected - Waiting for status to be reported*.
- An emergency fix still needs a pull request and green CI, or a deliberate `ruleset_enforcement = "disabled"` apply. This is slower than a direct push, on purpose.
- The first plan of `github/` is now 5 to add. Existing setups apply once more.
- A hand-made rule for `main` keeps working next to this one (GitHub applies the strictest combination) until it is deleted.
