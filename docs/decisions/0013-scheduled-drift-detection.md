# 0013. Daily read-only drift check that opens and closes one GitHub issue

- Status: Accepted
- Date: 2026-12-02

## Context

The deploy pipeline (ADR 0005) makes Azure match `main` when a change is merged. Between merges, nothing notices if Azure moves away from the code: a setting changed in the portal during troubleshooting, a resource deleted by hand, or a default changed by Azure. The next unrelated pull request then shows surprise changes in its plan, and a reviewer has to work out which ones are real. Azure Policy (ADR 0011) blocks some changes but not all, and the activity log records them but nobody reads it daily.

Options considered:

- **Scheduled `terraform plan -refresh-only`.** Shows only changes made outside Terraform, but misses a merged change that was never applied.
- **Scheduled plan that applies automatically.** Fixes drift with no human, but also undoes an emergency fix someone made on purpose, and bypasses the approval gate in ADR 0005.
- **Scheduled normal plan with `-detailed-exitcode`, report only.** Catches both kinds of difference, keeps every change behind the same approval.

## Decision

- A separate workflow, `.github/workflows/drift.yml`, runs `terraform plan -detailed-exitcode` for dev once a day and on demand. It uses the same OIDC login (the `main` branch federated credential), state key, tfvars file and `TF_VAR_` inputs as `deploy.yml`, so a clean environment shows no changes.
- Exit code 0 closes any open drift issue. Exit code 2 opens one issue labelled `drift`, or comments on the one already open, so repeat findings do not flood the issue list. Exit code 1 fails the run, which GitHub reports by email.
- The issue splits the plan's JSON into **changed outside Terraform** (`resource_drift`) and **planned changes** (`resource_changes`), because the fix is different: re-apply main, or change the code.
- The issue contains resource addresses and actions only. The repo is public and issue text is not masked, while the run log is (GitHub masks secret values such as the subscription ID).
- The workflow never applies. It uses its own concurrency group, not the deploy group, so a queued drift run cannot replace a deploy waiting for approval; the state lock with `-lock-timeout=10m` keeps it apart from a running apply.

## Consequences

- Drift is found within a day, and the issue history becomes an audit trail of manual changes.
- A merged change waiting for approval also shows as drift until it is applied. The issue text says so.
- The `env` block must be kept in step with `deploy.yml`, or the check reports false drift. A shared composite action can remove that duplication later.
- Only dev is checked, because prod is not deployed by the pipeline yet (see ROADMAP).
- GitHub turns off scheduled workflows in a public repo after 60 days with no commits. Re-enable it from the Actions tab if that happens.
- The workflow needs `issues: write`, the only new permission. It has no Azure write access beyond what plan uses, and plan writes nothing.
