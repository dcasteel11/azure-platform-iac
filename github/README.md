# github: deployment environments and branch protection as code

A small, separate Terraform root that manages two kinds of repository settings:

- the two [GitHub environments](https://docs.github.com/actions/deployment/targeting-different-environments/using-environments-for-deployment), the gates every apply in [deploy.yml](../.github/workflows/deploy.yml) waits on ([main.tf](main.tf))
- the `protect-main` [repository ruleset](https://docs.github.com/repositories/configuring-branches-and-merges-in-your-repository/managing-rulesets/about-rulesets), which decides how code reaches `main`, the branch that deploys ([branch-protection.tf](branch-protection.tf), see [below](#branch-protection-on-main))

The environments:

| Environment | Used by | Required reviewers | Branches allowed | Admin bypass |
|-------------|---------|--------------------|------------------|--------------|
| `dev` | `dev / terraform apply` | none by default (`dev_reviewers`) | `main` | off |
| `production` | `prod / terraform apply` | `production_reviewers` (at least 1) | `main` | off |

It uses the [integrations/github](https://registry.terraform.io/providers/integrations/github/latest/docs) provider, not azurerm, and needs no Azure account. GitHub settings are free.

## Why

- **Different rules per environment.** Before this, dev and prod both waited on one `production` environment, so every merge needed two approvals. Now dev deploys straight after merge and prod keeps a named reviewer.
- **The branch rule closes a real gap.** Entra ID trusts any token whose OIDC subject is `repo:<owner>/<repo>:environment:production`. Without a branch rule, a workflow on any branch of this repo could ask for that environment. With `main` as the only allowed branch, GitHub will not start the job anywhere else.
- **Settings you can review.** Clicking through Settings > Environments leaves no history. Here a change to who may approve prod is a pull request with a plan.

See [ADR 0022](../docs/decisions/0022-github-environments-as-code.md).

## Branch protection on main

The environments decide *where* a deploy may run from (`main` only). The ruleset decides *how* code gets onto `main`. Together they close the loop: the only way to change Azure is a pull request that passed CI and was merged.

| Rule | Setting | Why |
|------|---------|-----|
| Pull request required | yes, `required_approvals` approvals (default 0) | No direct pushes to the branch that deploys, by anyone. 0 because GitHub never lets you approve your own pull request |
| Stale approvals dismissed | yes | With 1 or more approvals, a push after the approval needs a new one |
| Review threads resolved | yes | An open review comment blocks the merge |
| Required status checks | the six `ci` jobs below, from GitHub Actions only | Red builds cannot merge, and no other app or token can post a fake green check with the same name |
| Up to date with main | `strict_status_checks` (default off) | On would mean updating every open pull request after each merge |
| Force push | blocked | History on `main` cannot be rewritten |
| Delete | blocked | `main` cannot be deleted |
| Bypass list | empty | The repo owner follows the same rules. The break-glass switch is `ruleset_enforcement = "disabled"`, applied from here, so it leaves a trace |

Required checks (the `name:` of each job in [ci.yml](../.github/workflows/ci.yml)): `fmt and validate`, `tflint`, `checkov`, `docs links`, `smoke test script`, `workflow lint`.

The deploy plan jobs are not required: on a fork or before Azure is connected they only print a notice, and the real plan is reviewed on the run page.

**A renamed job cannot lock you out.** A required check that no job reports stays *Expected - Waiting for status to be reported* forever and blocks every merge. To prevent that, this root reads `ci.yml` with `yamldecode(file(...))` and a precondition fails the plan if a required check is not one of its job names. The unit tests run that precondition against the real `ci.yml`, so a pull request that renames a CI job fails its own `fmt and validate` check until `required_status_checks` is updated too.

See [ADR 0023](../docs/decisions/0023-branch-ruleset-as-code.md).

## Inputs

| Name | Type | Default | Description |
|------|------|---------|-------------|
| `github_owner` | string | required | User or organization that owns the repo |
| `repository` | string | `"azure-platform-iac"` | Repository name without the owner |
| `production_reviewers` | list(string) | required | 1 to 6 usernames who may approve a prod apply |
| `dev_reviewers` | list(string) | `[]` | Usernames who must approve a dev apply. Empty means no approval |
| `production_wait_timer` | number | `0` | Minutes a prod apply waits after approval (0 to 43200) |
| `deployment_branch` | string | `"main"` | The only branch allowed to deploy |
| `prevent_self_review` | bool | `false` | Stop the person who started a run from approving it. Keep `false` when you are the only reviewer |
| `required_status_checks` | list(string) | the six `ci` job names | CI jobs that must pass before merging into `main`. Each must be a job name in `ci.yml` |
| `required_approvals` | number | `0` | Approvals a pull request needs (0 to 10) |
| `strict_status_checks` | bool | `false` | Require a pull request to be up to date with `main` before merging |
| `ruleset_enforcement` | string | `"active"` | `"active"` or `"disabled"` (break glass). `"evaluate"` needs GitHub Enterprise |
| `status_check_integration_id` | number | `15368` | App that must report the checks. 15368 is GitHub Actions; `null` accepts any source |

## Outputs

| Name | Description |
|------|-------------|
| `environments` | `["dev", "production"]` |
| `required_reviewer_ids` | Numeric user IDs that must approve, per environment |
| `deployment_branch` | The branch allowed to deploy |
| `branch_ruleset_id` | ID of the `protect-main` ruleset |
| `required_status_checks` | CI jobs that must pass before merging |

## Usage

Run it from your own computer. It is not part of the pipeline: the pipeline's identity is an Azure identity and has no admin rights on GitHub, and should not get them.

```bash
cd github
export GITHUB_TOKEN="$(gh auth token)"    # your own GitHub CLI login
terraform init
terraform plan -var github_owner=<you> -var 'production_reviewers=["<you>"]'
terraform apply -var github_owner=<you> -var 'production_reviewers=["<you>"]'
```

Or put the values in `github/terraform.tfvars` (Terraform reads it automatically; keep it out of Git if you prefer):

```hcl
github_owner          = "<you>"
production_reviewers  = ["<you>"]
production_wait_timer = 5
```

What a correct first plan looks like: `5 to add` (two environments, two branch policies, one ruleset), nothing to change or destroy. After apply, **Settings > Environments** shows `dev` and `production`, both with *Deployment branches and tags: 1 branch*, and `production` with *Required reviewers*. **Settings > Rules > Rulesets** shows `protect-main` as *Active*.

To check the ruleset works, try a direct push to `main` from your computer. It should be refused with *GH013: Repository rule violations found*:

```bash
git switch main && git commit --allow-empty -m "test: direct push" && git push
git reset --hard origin/main   # throw the test commit away
```

### If the environments already exist

Creating an environment in GitHub is a "create or update" call, so an existing `production` environment is simply taken over and its rules replaced by the ones here. A branch rule for `main` that you added by hand can make apply fail because the rule already exists. Delete that one rule in the GitHub settings and apply again.

A branch protection rule or ruleset for `main` that you made by hand is not taken over: it keeps working next to `protect-main`, and GitHub applies the strictest combination. Delete the hand-made one once `protect-main` is active, so the rules live in one place.

### State

This root keeps its state in a local `terraform.tfstate` file (ignored by Git). It only holds environment names, rule settings and numeric user IDs, nothing secret, and it is small enough to rebuild: if you lose it, `terraform apply` simply takes over the existing environments again. If you want it next to the platform state, add a `backend "azurerm"` block with the key `github.tfstate`.

## Design notes

- **Usernames in, IDs out.** GitHub's API wants numeric user IDs. The `github_user` data source looks each username up, so the code stays readable and a typo fails the plan.
- **`can_admins_bypass = false`.** As the repo owner you are an admin. Leaving bypass on would let you skip your own gate with one click, which makes the gate decorative.
- **`prevent_self_review = false` by default.** On a personal repo the person who merges is also the only reviewer. Turn it on when a second person can approve.
- **Custom branch policy, not "protected branches".** The protected-branches option lets any protected branch deploy, so adding a ruleset for another branch later would quietly widen who can deploy. A single explicit `main` rule is easier to read and to test, and `deployment_branch` drives both it and the ruleset.
- **A ruleset, not a classic branch protection rule.** Rulesets are where GitHub is adding features, show their bypass list openly, can be layered, and are free on public and personal repositories. The `github_repository_ruleset` resource takes the repository name directly.
- **dev with no reviewer.** dev is where a change is proven, and prod still cannot move until every dev job (apply, site upload and smoke test) has passed. Add yourself to `dev_reviewers` if you want to approve dev too.
- **Not managed here (yet):** repository secrets and variables, and Dependabot settings. Secrets in particular would end up in this root's state.

## Tests

```bash
cd github
terraform init -backend=false
terraform test
```

The tests use a mock GitHub provider, so they need no token. They check both environments, the reviewer lookup, the branch rule, that admins cannot bypass, and that prod without a reviewer is rejected. [branch_protection.tftest.hcl](tests/branch_protection.tftest.hcl) checks every rule of the ruleset, that it follows `deployment_branch`, that the checks only count from GitHub Actions, and that a required check missing from `ci.yml` fails the plan. CI runs them with the module tests.
