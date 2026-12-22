# Runbook

How to deploy, roll back, recover and destroy the platform. Every procedure says what to run, what to check, and how you know it worked. For a first-time setup start with [getting started](getting-started.md); for how the pieces fit see [architecture](architecture.md).

## Before you start

Most procedures go through the pipeline and need only a browser. The ones marked **local** need a shell with Terraform 1.9 or later and the Azure CLI. [Azure Cloud Shell](https://shell.azure.com) (Bash) has both.

```bash
git clone https://github.com/dcasteel11/azure-platform-iac.git
cd azure-platform-iac
az login                       # not needed in Cloud Shell
export ARM_SUBSCRIPTION_ID=$(az account show --query id -o tsv)
```

Local commands also need `backend.hcl`, which [bootstrap.sh](../bootstrap/bootstrap.sh) writes. It is not in Git. If you lost it, run the bootstrap again (it changes nothing that already exists) or write it by hand:

```hcl
resource_group_name  = "rg-plat-tfstate-eus-001"
storage_account_name = "stplattfstateeus001<suffix>"
container_name       = "tfstate"
key                  = "platform.dev.tfstate"
```

Then point Terraform at one environment's state. Always pass the key, so you know which state you are touching:

```bash
# dev
terraform init -reconfigure -backend-config=backend.hcl -backend-config="key=platform.dev.tfstate"
# prod
terraform init -reconfigure -backend-config=backend.hcl -backend-config="key=platform.prod.tfstate"
```

## Reading a plan

Every procedure below ends in a plan. Read the summary line first, then each resource:

| Symbol | Meaning | What to check |
|--------|---------|---------------|
| `+` create | A new resource | Expected from your change? |
| `~` update in-place | An attribute changes, the resource stays | Only the attributes you meant to change |
| `-/+` replace | Deleted and created again | Look for `# forces replacement`. A replaced Key Vault or VNet is an outage, so stop and ask why. In prod it also fails on the delete lock, see [Change something a lock protects](#change-something-a-lock-protects) |
| `-` destroy | Removed | Never expected in a normal change unless you removed code |
| `<=` read | A data source | Harmless |

`Plan: 0 to add, 0 to change, 0 to destroy` (or `No changes.`) means Azure already matches the code. A section called **Objects have changed outside of Terraform** means someone changed Azure directly; see [Drift issue](#drift-issue).

## Deploy

### Dev through the pipeline (normal path)

1. Create a branch, make the change, run the local checks:

   ```bash
   git switch -c my-change
   terraform fmt -recursive
   terraform init -backend=false && terraform validate
   ```

2. Push and open a pull request. Wait for `ci`, `deploy / dev / terraform plan` and `deploy / prod / terraform plan` to go green.
3. Open the `deploy` run and read **Terraform plan: dev** and **Terraform plan: prod** in the run summary (see the table above).
4. Merge. The `deploy` run on `main` plans dev again and applies it straight away in the `dev` environment. (If you set `dev_reviewers` in [github/](../github/README.md), it stops at **dev / terraform apply** with *Waiting for review* first: **Review deployments**, tick `dev`, **Approve and deploy**.)
5. Read **Terraform plan: dev** in the run summary while it applies. A dev apply you did not expect is still recoverable: dev is the place to find out, and prod has not moved.
6. Check it worked: the apply log ends with `Apply complete! Resources: N added, N changed, N destroyed.`, then the `deploy site` job prints the site URL and a smoke test table with every check `PASS` in its summary.
7. prod starts by itself: **prod / terraform plan** runs, then **prod / terraform apply** waits for review. Read **Terraform plan: prod** in the summary, then **Review deployments**, tick `production`, **Approve and deploy**, and check the same signs of success for prod.

If any dev job fails (or a dev approval is rejected), prod is skipped and stays as it was. Fix dev first; the next run on `main` promotes again.

If the plan on `main` has no changes, apply is skipped (shown grey) and only the site is uploaded. That is expected for docs or `app/` changes.

### Re-run a deploy without a code change

Actions > **deploy** > **Run workflow** > branch `main`. Use it after fixing something in Azure or GitHub settings (a role, a secret) that made the last run fail. A saved plan is only valid for the run that made it, so re-run the whole workflow, not just the failed apply job.

### Prod by hand (break glass)

The pipeline promotes to prod after dev. Only when the pipeline itself is broken, apply prod from Cloud Shell or a laptop with your own login:

```bash
terraform init -reconfigure -backend-config=backend.hcl -backend-config="key=platform.prod.tfstate"
terraform plan -var-file=environments/prod.tfvars -out=prod.tfplan
terraform apply prod.tfplan
```

Apply only from `main` with a clean `git status`, so prod always matches reviewed code. `*.tfplan` files are ignored by Git; delete them afterwards because they can hold sensitive values.

### Change something a lock protects

prod's resource groups carry a `CanNotDelete` lock ([modules/resource-locks](../modules/resource-locks/), [ADR 0024](decisions/0024-delete-locks-on-prod.md)). Creating and changing things works as usual. But if the prod plan shows any `-` destroy or `-/+` replace inside `rg-plat-core-prod-*` or `rg-plat-app-prod-*` (including an NSG rule, a diagnostic setting or a Key Vault role assignment), the prod apply fails with:

```text
ScopeLocked: The scope '...' cannot perform delete operation because following scope(s) are locked: '.../resourceGroups/rg-plat-core-prod-eus-001'
```

Azure refused the delete, so the locked resource is untouched. Other changes in the same apply that finished before the error stay applied, and dev already applied; the next successful apply completes the rest. To make the change on purpose:

1. **Pull request 1, lift the lock.** In `environments/prod.tfvars` set `resource_group_locks_enabled = false`. The prod plan must show only `module.resource_locks[0]...` lines, as `-` destroy. Merge and approve. Owners get a `resource-lock-delete` email; that one is expected.
2. **Pull request 2, the change and the lock back.** Your change, plus `resource_group_locks_enabled = true` again. Because of `depends_on`, Terraform makes the change first and puts the locks back last. Check the prod plan shows your delete or replace and `+` create for the two locks.
3. **Check it worked:** `az lock list --resource-group rg-plat-core-prod-eus-001 -o table` shows `cannot-delete` again.

Do not leave prod unlocked between the two pull requests longer than you need. The daily drift check does not report a missing lock while the code says `false`.

## Roll back

Pick the first option that fits. They are in order of safety.

### 1. Revert the change in Git (preferred)

The code on `main` is the source of truth, so the cleanest rollback is a new commit that undoes the bad one, through the normal review and approval:

```bash
git switch main && git pull
git log --oneline -5                 # find the merge commit of the bad change
git switch -c revert-bad-change
git revert -m 1 <merge-commit-sha>   # -m 1 keeps main's side of the merge
git push -u origin revert-bad-change
```

Open a pull request, check that its plan undoes exactly the bad change, merge and approve. Not everything comes back this way: a deleted resource is created again empty (see the next section).

### 2. Recover a deleted Key Vault or secret

Key Vault keeps deleted vaults and secrets for the soft delete period (dev 7 days, prod 30 days).

- **Vault deleted** (by a destroy or in the portal): run the deploy again. `recover_soft_deleted_key_vaults = true` in [providers.tf](../providers.tf) makes Terraform recover the vault and its secrets instead of failing on the name. To recover by hand: portal > Key vaults > **Manage deleted vaults**.
- **One secret deleted**:

  ```bash
  az keyvault secret list-deleted --vault-name <vault-name> --query "[].name" -o tsv
  az keyvault secret recover --vault-name <vault-name> --name <secret-name>
  ```

  You need a Key Vault role that allows recovery, for example Key Vault Secrets Officer.

### 3. Restore an earlier state file (last resort)

Only when the state itself is wrong (for example a bad `terraform state rm` or `import`). Blob versioning keeps every earlier version of the state.

1. Make sure nothing is running: no `deploy` or `drift` run in progress.
2. Keep a copy of the current state: `terraform state pull > state-backup.json`.
3. List the versions:

   ```bash
   az storage blob list --account-name <state-account> --container-name tfstate \
     --prefix platform.dev.tfstate --include v --auth-mode login \
     --query "[].{version:versionId, current:isCurrentVersion, modified:properties.lastModified}" -o table
   ```

4. In the portal: storage account > Containers > `tfstate` > `platform.dev.tfstate` > **Versions**, select the version from before the mistake, **Make current version**.
5. Run `terraform plan -var-file=environments/dev.tfvars`. It should show only the difference between that state and Azure, never a surprise destroy. If it does show one, make the backup current again.

Delete `state-backup.json` afterwards. State files can contain secrets.

## Respond to an alert

### Drift issue

The daily [drift check](../.github/workflows/drift.yml) opened (or commented on) an issue labelled `drift`. The title says which environment, for example "Drift detected in prod"; each environment has its own issue.

1. Open the linked run and read the full plan in the log.
2. **Changed outside Terraform** lists what someone changed in the portal or CLI. Decide:
   - The change was a mistake: Actions > **deploy** > **Run workflow** on `main` and approve. Terraform puts it back.
   - The change should stay: make the same change in code through a pull request. Once applied, the plan is clean.
3. **Planned changes** with nothing outside Terraform usually means a merged change waiting for approval. Approve or reject the waiting deploy.
4. The next clean drift run of that environment closes its issue (a clean dev run does not close the prod one). To check right away: Actions > **drift** > **Run workflow**.

### Site issue

The daily `live site check` job in [drift.yml](../.github/workflows/drift.yml) opened (or commented on) an issue labelled `site`, one per environment ("Live site check failed in prod"). The issue has the smoke test table; the `FAIL` rows say what is wrong.

1. One header `FAIL`: compare the live headers with `app/staticwebapp.config.json`. If a merged change to that file is still waiting for approval in the deploy workflow, approve it; otherwise Actions > **deploy** > **Run workflow** on `main` uploads `app/` again and re-tests it.
2. Every check `FAIL` with a connection error: the site is down or gone. Check the Static Web App in the `app` resource group and the Service Health alert email (step 14). If the app was deleted, the drift issue will list it too; a deploy run puts it back.
3. To check right away after a fix: Actions > **drift** > **Run workflow**. A passing check closes the issue.

### Budget email

Azure emails subscription Owners at 50% and 80% of the monthly budget and when the forecast reaches 100%.

1. Portal > Cost Management > **Cost analysis**, group by **Resource** to find what costs money.
2. If it is not in this repo, it was created by hand: delete it. If it is, decide whether to turn it off in tfvars (for example `key_vault_private_endpoint_enabled = false`) and deploy.

### Security alert email

An email from the `plat-alerts` action group means one of the watched operations succeeded (see [modules/alerts](../modules/alerts/README.md)), or Azure posted a Service Health notice.

1. Open the link in the email, or portal > Monitor > **Activity log**, and find the entry. **Event initiated by** shows who made the change.
2. If it was the pipeline's identity during an approved deploy, it is expected (Key Vault role assignments and NSG rules are managed in code). Nothing to do.
3. If it was a person:
   - Expected (for example you granted yourself a Key Vault role in the portal): bring it into code through a pull request, or remove it.
   - Not expected: remove the role assignment or exemption, restore the policy assignment, NSG rule or a removed `cannot-delete` lock by running the deploy workflow on `main`, and recover a deleted Key Vault from Key vaults > **Manage deleted vaults**. Then find out how the account was used.
4. Service Health: read the notice in portal > Service Health. **Action required** notices usually have a deadline.

For a large planned change that would send many emails, add `enabled = false` to the `module "alerts"` block in [main.tf](../main.tf) in the same pull request and remove it in the next one.

### Log volume email

An `alert-log-volume-...` email means a workspace took in more than 80% of its daily cap in the last 24 hours. The alert name ends in the workspace name, so `alert-log-volume-log-plat-prod-eus-001` is prod. Both environments send through dev's action group, so the email looks the same; read the name. At 100% Azure drops new logs, including the Key Vault audit log, until the workspace's daily reset hour.

1. Portal > the workspace named in the alert (for example `log-plat-dev-eus-001`) > **Logs**, find the table that grew:

   ```kusto
   Usage
   | where TimeGenerated > ago(7d) and IsBillable == true
   | summarize MB = sum(Quantity) by bin(TimeGenerated, 1d), DataType
   | order by TimeGenerated desc, MB desc
   ```

2. Check if the cap was already hit. Any row here means logs were dropped:

   ```kusto
   _LogOperation
   | where TimeGenerated > ago(2d) and Detail contains "OverQuota"
   ```

3. Fix the source, not the cap: for NSG logs, set `network_diagnostics_enabled = false` in that environment's tfvars until you know why they grew. Raise `log_analytics_daily_quota_gb` only if dev and prod together stay at or below 0.15.
4. A second email says the alert is resolved once the 24 hour total is back under the threshold.

### Defender plan changed

A `defender-plan-write` email, or a drift issue that lists `module.defender[0].azurerm_security_center_subscription_pricing.this["<plan>"]`, means a Defender for Cloud plan changed outside Terraform, usually a paid plan switched on in the portal.

1. Portal > Microsoft Defender for Cloud > **Environment settings** > the subscription > **Defender plans** shows which plan is **On**.
2. Not wanted (the usual case on a free account): Actions > **deploy** > **Run workflow** on `main` and approve. The apply sets the plan back to Free. Paid plans bill for the time they are on, so do this the same day.
3. Wanted: change that plan to `Standard` in code and set `allow_paid_plans = true` (see [modules/defender](../modules/defender/README.md)), through a pull request.

The first apply of the defender module sends one such email per plan (11). That is expected.

### Pipeline failures

| Error | Where | Cause and fix |
|-------|-------|---------------|
| `AADSTS700213: No matching federated identity record` | `azure login (OIDC)` | The token subject does not match a federated credential. See [bootstrap troubleshooting](../bootstrap/README.md#troubleshooting) |
| `AuthorizationPermissionMismatch` | `check state access` | The pipeline identity lacks Storage Blob Data Contributor on the state account, or it was granted minutes ago. Run the bootstrap again, wait 5 minutes, re-run |
| `Error acquiring the state lock` | `terraform plan` or `apply` | Another run holds the lock. Wait for it. If no run is active (a run was killed), see [Clear a stuck lock](#clear-a-stuck-lock) |
| `Saved plan is stale` | `terraform apply` | State changed after the plan was made (another apply, or a drift fix). Re-run the whole workflow and approve the new plan |
| `MissingSubscriptionRegistration` | `terraform apply` | The subscription is not registered for a service. Add the namespace to `resource_providers_to_register` in [providers.tf](../providers.tf) and to `PROVIDER_NAMESPACES` in [terraform-environment.yml](../.github/workflows/terraform-environment.yml) (registered by the [shared init action](../.github/actions/terraform-azure-init/README.md)) |
| `RequestDisallowedByPolicy` | `terraform apply` | Azure Policy blocked the request: a region outside the allowed list, or a public IP on a NIC. Fix the code; do not remove the policy to get past it |
| Pull request stuck on *Expected - Waiting for status to be reported* | Pull request checks | A required check in the `protect-main` ruleset has no matching job, usually because a job in `ci.yml` was renamed. Put the new name in `required_status_checks` in [github/](../github/README.md#branch-protection-on-main) and apply (the `terraform test` in CI catches this on the pull request that renames the job) |
| `Warning: Check block assertion failed` ... `action group of the "dev" environment was not found` | `prod / terraform plan` (a warning, the plan still passes) | prod's log volume alert sends through dev's action group, which prod looks up by name ([ADR 0026](decisions/0026-shared-action-group-lookup.md)). dev has not been applied yet, or its `alerts_enabled` is false, so the plan leaves the alert out. Apply dev (the [first deploy](getting-started.md#6-first-deploy) does), and the next prod plan adds it. Never create a second action group in prod to get past it |
| `Check: CKV_...` ... `FAILED for resource` | `checkov` (CI) | A security check failed on the pull request; the merge is blocked. Fix the setting if you can. If the risk is accepted on purpose, add `#checkov:skip=<ID>:<reason>` inside that one resource block and explain it in the pull request. After a Dependabot Checkov upgrade, a failure means the new version added a check: same choice. See [ADR 0027](decisions/0027-checkov-blocking-gate.md). Run `checkov` locally to reproduce |
| `deploy site` says there is no site to deploy | `deploy site` | `static_web_app_enabled` is false, or the first apply has not run yet |
| `Smoke test failed after 8 rounds` | `deploy site` / `smoke test` | The live site does not match `app/staticwebapp.config.json`. The run summary table names the failing check. A header `FAIL` usually means a typo or a JSON mistake in the config; fix it and merge, the next deploy re-uploads. If every check fails with HTTP `000`, the site is unreachable: check the app in the portal and [Azure status](https://azure.status.microsoft/). See [scripts/README.md](../scripts/README.md) |

### Clear a stuck lock

**Local.** Only when you are sure no run is active (check the Actions tab), because two runs writing state at once can corrupt it.

```bash
terraform init -reconfigure -backend-config=backend.hcl -backend-config="key=platform.dev.tfstate"
terraform plan -var-file=environments/dev.tfvars    # prints the lock ID in the error
terraform force-unlock <LOCK_ID>
```

The lock is a lease on the state blob, so the portal shows the blob as **Leased** until it is cleared.

## Destroy

Removes everything Terraform created, for example to stop all costs after a demo. The bootstrap resources are removed last, separately. **Local.**

1. Stop the pipelines from putting things back: Actions > **drift** > **...** > **Disable workflow**, and do not merge anything to `main` until you are done.
2. Destroy prod first, then dev. dev owns the subscription guardrails (budget, policy, activity log), so they stay in place until the end, and it owns the action group that prod's log volume alert sends to.

   ```bash
   # prod
   terraform init -reconfigure -backend-config=backend.hcl -backend-config="key=platform.prod.tfstate"
   terraform plan -destroy -var-file=environments/prod.tfvars -out=destroy.tfplan
   terraform apply destroy.tfplan

   # dev
   terraform init -reconfigure -backend-config=backend.hcl -backend-config="key=platform.dev.tfstate"
   terraform plan -destroy -var-file=environments/dev.tfvars -out=destroy.tfplan
   terraform apply destroy.tfplan
   ```

   Read each destroy plan before applying: every line should be `-` destroy, and the count should match what you expect. In prod the two `module.resource_locks[0]` locks are destroyed first, so the rest is not blocked. That needs lock rights, which your Owner login has.
3. Check it worked: `Destroy complete!`, then `terraform state list` prints nothing, and the portal shows no `rg-plat-core-*` or `rg-plat-app-*` resource groups.
4. Remove the bootstrap resources (state account and GitHub identity) only if you are finished with the platform. See [Remove everything](../bootstrap/README.md#remove-everything).

What stays behind after a destroy:

- **Soft-deleted Key Vaults.** The provider is set not to purge them, so a mistaken destroy can be undone. The name stays reserved for the retention period (dev 7 days, prod 30 days). Deploying again recovers the vault. prod has purge protection, so nobody can purge it early, not even an Owner.
- **`NetworkWatcherRG`.** Azure creates it on its own when the first VNet appears. It is free; delete it in the portal if you want.
- **The state blobs.** They remain in the `tfstate` container, nearly empty, until you delete the bootstrap resource group.
