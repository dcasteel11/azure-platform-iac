# Getting started

From nothing to a deployed platform in your own Azure subscription, in about an hour. You need a GitHub account, a phone and a payment card (Azure uses the card to verify identity on a free account).

What you will end up with: the dev environment from the [architecture](architecture.md) running in your subscription, deployed by GitHub Actions with no stored passwords, a budget alert, and a daily drift check. Everything stays inside free-tier limits.

## 1. Create an Azure free account

1. Go to [azure.microsoft.com/free](https://azure.microsoft.com/free) and sign up with a Microsoft account.
2. Check the current terms on that page before you start. The free account gives a short-term credit plus a list of services that are free for 12 months or always free; after the credit period you are asked to move to pay-as-you-go to keep the subscription. This platform only uses always-free or near-zero-cost services either way, and the budget in step 6 warns you before anything adds up.
3. When it finishes, open the [Azure portal](https://portal.azure.com) > **Subscriptions**. You should see one subscription (usually "Azure subscription 1") and your role should be **Owner**.

## 2. Get the code into your GitHub account

Fork [dcasteel11/azure-platform-iac](https://github.com/dcasteel11/azure-platform-iac) (or create your own repo from it). On a fork, open the **Actions** tab and click **I understand my workflows, go ahead and enable them**, because GitHub turns workflows off on new forks.

At this point `ci` runs and `deploy` skips with the notice *Azure secrets or state variables are not set*. That is expected.

To try the checks on your own computer first (no Azure needed), install [Git](https://git-scm.com/downloads) and [Terraform](https://developer.hashicorp.com/terraform/install) 1.9 or later:

```bash
git clone https://github.com/<you>/azure-platform-iac.git
cd azure-platform-iac
terraform fmt -check -recursive
terraform init -backend=false
terraform validate
terraform -chdir=modules/naming init -backend=false
terraform -chdir=modules/naming test
```

`Success! The configuration is valid.` and `N passed, 0 failed.` mean your copy is healthy.

## 3. Run the bootstrap

The bootstrap creates the two things Terraform cannot create for itself: the storage account that holds state, and the identity GitHub uses to log in (with federated credentials, so there is no secret). Read [bootstrap/README.md](../bootstrap/README.md) for what it creates and why.

Open [Azure Cloud Shell](https://shell.azure.com), choose **Bash**, and run:

```bash
git clone https://github.com/<you>/azure-platform-iac.git
cd azure-platform-iac
GITHUB_REPO=<you>/azure-platform-iac bash bootstrap/bootstrap.sh
```

It ends with `==> Done` and prints six values. Keep that output open for the next step. It also writes `backend.hcl` in that folder for local Terraform runs.

## 4. Connect GitHub to Azure

In your repo on GitHub: **Settings > Secrets and variables > Actions**.

1. **Secrets** tab > **New repository secret**, one each, values from the bootstrap output:
   - `AZURE_CLIENT_ID`
   - `AZURE_TENANT_ID`
   - `AZURE_SUBSCRIPTION_ID`
2. **Variables** tab > **New repository variable**, one each:
   - `TFSTATE_RESOURCE_GROUP`
   - `TFSTATE_STORAGE_ACCOUNT`
   - `TFSTATE_CONTAINER`

These are identifiers, not passwords. They are stored as secrets so they stay out of logs and out of the code.

Optional, both can be added later:

| Name | Type | Value | Effect |
|------|------|-------|--------|
| `BUDGET_ALERT_EMAILS` | Secret | `["you@example.com"]` | Extra budget alert recipients. Subscription Owners get alerts anyway |
| `KEY_VAULT_ROLE_ASSIGNMENTS` | Variable | See below | Lets you read and write secrets in the Key Vault |

For `KEY_VAULT_ROLE_ASSIGNMENTS`, get your own object ID in Cloud Shell with `az ad signed-in-user show --query id -o tsv`, then set the variable to:

```json
{"owner":{"principal_id":"<your object id>","role_definition_name":"Key Vault Secrets Officer","principal_type":"User"}}
```

## 5. Add the approval gate

The pipeline applies dev in the GitHub environment `dev` and prod in `production` (the bootstrap created a federated credential for each). Give them their rules in one of two ways.

**With Terraform (recommended)**, from your own computer with the [GitHub CLI](https://cli.github.com/) signed in:

```bash
cd github
export GITHUB_TOKEN="$(gh auth token)"
terraform init
terraform apply -var github_owner=<you> -var 'production_reviewers=["<you>"]'
```

Read the plan before typing `yes`: 5 to add (two environments, two deployment branch rules, and the `protect-main` ruleset). See [github/README.md](../github/README.md).

The ruleset means `main` only changes through a pull request whose CI checks passed, and nobody (you included) can push to it directly, force push or delete it. Check it under **Settings > Rules > Rulesets**.

**By hand:** **Settings > Environments > New environment**, name it exactly `production`. Tick **Required reviewers** and add yourself, untick **Allow administrators to bypass**, set **Deployment branches and tags** to *Selected branches and tags* and add `main`, then **Save protection rules**. Create `dev` the same way with only the `main` branch rule. Then **Settings > Rules > Rulesets > New branch ruleset**: target `main`, tick **Restrict deletions**, **Require a pull request before merging** (0 approvals), **Require status checks to pass** (add the six `ci` job names listed in [github/README.md](../github/README.md#branch-protection-on-main)) and **Block force pushes**, set enforcement to **Active**.

Every prod apply now waits for you to approve it. dev applies without waiting, and only from `main`.

## 6. First deploy

1. **Actions > deploy > Run workflow**, branch `main`, **Run workflow**.
2. `check Azure settings` and `dev / terraform plan` run. Open the run and read the **Terraform plan: dev** summary. A first plan creates about 40 resources: resource groups, budget, workspace, network, Key Vault, policy assignments and the Static Web App. Nothing should be destroyed. See [Reading a plan](runbook.md#reading-a-plan).
3. `dev / terraform apply` starts on its own in the `dev` environment (no approval unless you set `dev_reviewers`).
4. The apply takes a few minutes, then `dev / deploy site` uploads the sample site, prints its URL and smoke tests it.
5. Only if all of dev passed, prod starts: read **Terraform plan: prod** (fewer resources, because the budget, policy, alerts and Defender settings are owned by dev; prod's log volume alert reuses dev's action group, which is why dev always goes first), then approve `prod / terraform apply`: click **Review deployments**, tick `production`, **Approve and deploy**. prod gets its own site URL.

If a step fails, the [pipeline failures table](runbook.md#pipeline-failures) lists the common errors and fixes.

## 7. Check that it worked

- **Site:** open the URL from the `deploy site` summary. You should see the sample page over HTTPS. The same summary has a smoke test table; every row should say `PASS`.
- **Portal:** Resource groups shows `rg-plat-core-dev-eus-001` and `rg-plat-app-dev-eus-001`, each resource tagged with `environment`, `workload`, `owner`, `cost-center` and `managed-by`.
- **Guardrails:** Policy > **Assignments** lists the `plat-` assignments. Compliance results take up to a day to appear. Cost Management > **Budgets** shows `budget-plat-dev-eus-001`.
- **Logs:** open the workspace `log-plat-dev-eus-001` > **Logs** and run `AzureActivity | take 10`. Entries can take 15 minutes to arrive.
- **Drift:** **Actions > drift > Run workflow**. A green run with no issue opened means Azure matches the code.
- **Locally** (Cloud Shell, in the folder with `backend.hcl`):

  ```bash
  export ARM_SUBSCRIPTION_ID=$(az account show --query id -o tsv)
  terraform init -backend-config=backend.hcl
  terraform plan -var-file=environments/dev.tfvars
  terraform output
  ```

  The plan should say `No changes.` because the pipeline already applied everything.

## 8. Make your first change

Try the full loop with something small, for example raising the budget in [environments/dev.tfvars](../environments/dev.tfvars):

```bash
git switch -c budget-20
# edit environments/dev.tfvars: budget_amount = 20
terraform fmt -check -recursive
git commit -am "Raise the dev budget to 20"
git push -u origin budget-20
```

Open a pull request. The plan should show `1 to change` on the budget and nothing else. Merge, approve, and check the new amount in Cost Management.

## What next

- Day-to-day operations, rollback and destroy: [runbook.md](runbook.md)
- Why things are built this way: [decisions/](decisions/README.md)
- Each module's inputs and outputs: the README in each folder under [modules/](../modules/)
- To remove everything and stop all costs: [Destroy](runbook.md#destroy)
