# 0019. Share the Azure login and init steps in a local composite action

- Status: Accepted
- Date: 2026-12-10

## Context

Five jobs in two workflows log in to Azure and run `terraform init` against the remote state: plan, apply and deploy site in `deploy.yml`, and the drift check and live site check in `drift.yml` (ADR 0013, ADR 0018). Each had its own copy of the same four or five steps, about 150 lines in total. The copies had already drifted: the provider list was written out twice, only the plan and apply jobs checked state access, and only those two turned on Terraform debug logs on a debug re-run. A new provider namespace, a new `azure/login` major version or a change to the init flags had to be made in up to five places, and missing one shows up only on a real Azure run.

Options considered:

- **Leave the copies.** Simple to read top to bottom, but every change is five edits and a reviewer has to compare them by eye.
- **Reusable workflow (`workflow_call`).** Shares whole jobs, not steps. The jobs differ in what they do after init (plan, apply a saved plan, upload a site, open issues), and a called workflow cannot share a job's working directory with the caller, so the plan file and state outputs would have to be passed around as artifacts.
- **Local composite action.** Shares a list of steps inside each job. Lives in the repo, so changes are reviewed with the workflows that use it, with no versioning or release to manage.

## Decision

- Add `.github/actions/terraform-azure-init/action.yml`: install Terraform (wrapper off), `azure/login` with OIDC, optional state access check, optional provider registration, `terraform init` with the backend settings.
- Every value comes in as an input. Inputs reach shell scripts through `env:`, never as `${{ }}` inside `run:`, to rule out script injection.
- Two switches cover the real differences between jobs: `check-state-access` (default on) and `register-providers` (default empty). Read-only jobs never register providers, because registration is a write.
- The provider list moves to one `PROVIDER_NAMESPACES` value in `deploy.yml`.
- Composite steps cannot use `timeout-minutes`, so the action uses the `timeout` command with the same limits as before.
- CI gets a `workflow lint` job that runs `actionlint` (pinned version). It checks every workflow and fails when a workflow passes an input the action does not define or leaves out a required one.
- Dependabot also scans `/.github/actions/*`, so the actions pinned inside the composite action stay current.

## Consequences

- One place to change login and init for every pipeline job. `deploy.yml` and `drift.yml` lose about 100 lines between them.
- The drift check now also runs the state access check, so a missing storage role fails with a readable error instead of a slow init.
- All five jobs now turn on Terraform debug logs on a debug re-run, not just plan and apply.
- Reading a job now means opening a second file to see the setup steps. The action's README lists what each job turns on.
- Open Dependabot PRs that bump `azure/login` or `hashicorp/setup-terraform` in the workflows will conflict after this merges; Dependabot rebases or reopens them against the action file.
- Not shared yet: the `check` job and the "open, comment on or close one issue" steps, which appear in `drift.yml` twice. They are on the roadmap.
- $0: no Azure resources change. The Terraform code and state are untouched, so the next plan shows no changes from this step.
