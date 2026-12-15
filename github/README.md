# github: deployment environments as code

A small, separate Terraform root that manages this repository's two [GitHub environments](https://docs.github.com/actions/deployment/targeting-different-environments/using-environments-for-deployment), the gates every apply in [deploy.yml](../.github/workflows/deploy.yml) waits on:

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

## Outputs

| Name | Description |
|------|-------------|
| `environments` | `["dev", "production"]` |
| `required_reviewer_ids` | Numeric user IDs that must approve, per environment |
| `deployment_branch` | The branch allowed to deploy |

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

What a correct first plan looks like: `4 to add` (two environments, two branch policies), nothing to change or destroy. After apply, **Settings > Environments** shows `dev` and `production`, both with *Deployment branches and tags: 1 branch*, and `production` with *Required reviewers*.

### If the environments already exist

Creating an environment in GitHub is a "create or update" call, so an existing `production` environment is simply taken over and its rules replaced by the ones here. A branch rule for `main` that you added by hand can make apply fail because the rule already exists. Delete that one rule in the GitHub settings and apply again.

### State

This root keeps its state in a local `terraform.tfstate` file (ignored by Git). It only holds environment names, rule settings and numeric user IDs, nothing secret, and it is small enough to rebuild: if you lose it, `terraform apply` simply takes over the existing environments again. If you want it next to the platform state, add a `backend "azurerm"` block with the key `github.tfstate`.

## Design notes

- **Usernames in, IDs out.** GitHub's API wants numeric user IDs. The `github_user` data source looks each username up, so the code stays readable and a typo fails the plan.
- **`can_admins_bypass = false`.** As the repo owner you are an admin. Leaving bypass on would let you skip your own gate with one click, which makes the gate decorative.
- **`prevent_self_review = false` by default.** On a personal repo the person who merges is also the only reviewer. Turn it on when a second person can approve.
- **Custom branch policy, not "protected branches".** The protected-branches option follows branch protection rules, which this repo does not manage in code. A single explicit `main` rule is easier to read and to test.
- **dev with no reviewer.** dev is where a change is proven, and prod still cannot move until every dev job (apply, site upload and smoke test) has passed. Add yourself to `dev_reviewers` if you want to approve dev too.
- **Not managed here (yet):** branch protection on `main`, repository secrets and variables, and Dependabot settings. Secrets in particular would end up in this root's state.

## Tests

```bash
cd github
terraform init -backend=false
terraform test
```

The tests use a mock GitHub provider, so they need no token. They check both environments, the reviewer lookup, the branch rule, that admins cannot bypass, and that prod without a reviewer is rejected. CI runs them with the module tests.
