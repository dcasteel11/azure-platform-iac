# terraform-azure-init (composite action)

The shared start of every pipeline job that talks to Azure. It installs Terraform, logs the Azure CLI in with OIDC, optionally checks the state container and registers resource providers, and runs `terraform init` against the remote state.

Used by five jobs: `terraform plan`, `terraform apply` and `deploy site` in [deploy.yml](../../workflows/deploy.yml), and `terraform drift check` and `live site check` in [drift.yml](../../workflows/drift.yml). Before this action, each of those jobs had its own copy of these steps (about 150 lines in total), and the copies had already started to differ. See [ADR 0019](../../../docs/decisions/0019-shared-init-composite-action.md).

## What a composite action is

A composite action is a list of workflow steps saved in an `action.yml` file and called with `uses:` like any published action. It is the GitHub Actions version of a Terraform module: inputs in, steps run, no copy and paste. Because it lives in this repository (`uses: ./.github/actions/terraform-azure-init`), a change to it is reviewed in the same pull request as the workflows that call it.

## Inputs

| Name | Required | Default | Description |
|------|----------|---------|-------------|
| `terraform-version` | yes | | Terraform CLI version to install |
| `client-id` | yes | | `AZURE_CLIENT_ID` secret (OIDC app registration) |
| `tenant-id` | yes | | `AZURE_TENANT_ID` secret |
| `subscription-id` | yes | | `AZURE_SUBSCRIPTION_ID` secret |
| `state-resource-group` | yes | | `TFSTATE_RESOURCE_GROUP` variable |
| `state-storage-account` | yes | | `TFSTATE_STORAGE_ACCOUNT` variable |
| `state-container` | yes | | `TFSTATE_CONTAINER` variable |
| `state-key` | yes | | State blob name, for example `platform.dev.tfstate` |
| `check-state-access` | no | `"true"` | List the state container before init, so a wrong name or missing role fails fast with a readable error |
| `register-providers` | no | `""` | Space separated provider namespaces to register. Empty skips the step |

## Outputs

None. After it runs, the job has `terraform` on the path, a logged-in Azure CLI, and an initialised working directory, so the next step can run `terraform plan`, `terraform apply` or `terraform output`.

## Usage

```yaml
steps:
  - uses: actions/checkout@v7 # required first: the action is read from the checkout

  - uses: ./.github/actions/terraform-azure-init
    with:
      terraform-version: ${{ env.TF_VERSION }}
      client-id: ${{ secrets.AZURE_CLIENT_ID }}
      tenant-id: ${{ secrets.AZURE_TENANT_ID }}
      subscription-id: ${{ secrets.AZURE_SUBSCRIPTION_ID }}
      state-resource-group: ${{ vars.TFSTATE_RESOURCE_GROUP }}
      state-storage-account: ${{ vars.TFSTATE_STORAGE_ACCOUNT }}
      state-container: ${{ vars.TFSTATE_CONTAINER }}
      state-key: ${{ env.STATE_KEY }}
      register-providers: ${{ env.PROVIDER_NAMESPACES }} # only in jobs that may write

  - run: terraform plan -var-file="$TFVARS_FILE"
```

The calling workflow still sets `ARM_USE_OIDC`, `ARM_CLIENT_ID`, `ARM_TENANT_ID` and `ARM_SUBSCRIPTION_ID` in its `env`. Terraform reads those, and composite steps inherit the caller's environment.

## How each job uses it

| Job | State access check | Provider registration | Why |
|-----|--------------------|-----------------------|-----|
| terraform plan | on | on | First job to touch Azure: fail early and readably |
| terraform apply | on | on | Same, and a new namespace may be needed by this apply |
| deploy site | off | off | Only reads outputs from state |
| terraform drift check | on | off | Read-only job: registering a provider is a write |
| live site check | off | off | Only reads the site URL from state |

## Design notes

- **Secrets go in through `with:`.** A composite action cannot read `secrets` or `vars` itself. The values are still masked in logs, because GitHub masks a secret wherever it appears.
- **Inputs reach shell scripts as `env:`, not as `${{ }}` inside `run:`.** Text pasted into a script by `${{ }}` is run as shell code, so a value with a quote or `$(...)` in it could break or hijack the step. Reading `"$SA"` from the environment cannot.
- **Timeouts use the `timeout` command.** `timeout-minutes` is not allowed on steps inside a composite action, so `timeout 120` (state check), `timeout 600` (each provider registration) and `timeout 240` (init) keep the old limits.
- **`terraform_wrapper: false`.** The setup action's wrapper replaces Terraform's exit codes and output with its own; the pipeline depends on the real `-detailed-exitcode` and `terraform output -json`.
- **Checked by CI.** The `workflow lint` job in [ci.yml](../../workflows/ci.yml) runs `actionlint`, which reads this `action.yml` and fails a workflow that passes an unknown input or leaves out a required one.
- **Kept current by Dependabot.** [dependabot.yml](../../dependabot.yml) lists `/.github/actions/*` so the actions pinned inside (`hashicorp/setup-terraform`, `azure/login`) get update PRs too.
