# 0024. Delete locks on prod resource groups, managed by Terraform

- Status: Accepted
- Date: 2026-12-17

## Context

Everything in prod can be deleted by anyone who holds Contributor on the subscription: a person in the portal, a script with the wrong resource group name, or a leaked pipeline token. RBAC answers *who* may delete, but it is one step: if you have the role, the delete happens. The security alerts (ADR 0015) only email after the fact, and soft delete only covers Key Vault.

Azure management locks add a second step. A `CanNotDelete` lock on a resource group blocks deletes of the group and everything in it, for every identity, until the lock is removed, and removing it needs `Microsoft.Authorization/locks/delete`, which Contributor does not have.

Options considered:

- **No locks, rely on RBAC and alerts.** Simple, but one mistake is enough to lose prod.
- **Locks created by hand in the portal.** Works, but Terraform does not know about them: a destroy or a replace then fails halfway, and a lock removed by hand is never put back.
- **`ReadOnly` locks.** Stronger, but they also block POST calls the pipeline needs (the Static Web App deployment token, storage keys), so every prod deploy would break.
- **Locks in Terraform, giving the pipeline Owner or User Access Administrator.** Those built-in roles are the only ones with lock rights, but both can also grant any role to anyone, which undoes the narrow roles from ADR 0011.
- **Locks in Terraform with a custom role that only has the three lock actions.** The smallest grant that works.

## Decision

- New module [modules/resource-locks](../../modules/resource-locks/) puts a `CanNotDelete` lock named `cannot-delete` on every resource group it is given. It rejects `ReadOnly` and subscription scopes.
- The root module calls it with `module.resource_groups.ids` when `resource_group_locks_enabled` is true. prod turns it on, dev leaves it off.
- The module call has `depends_on` on every module that puts resources in the groups, so the lock is created after them and destroyed before them. `terraform destroy` keeps working in one step.
- [bootstrap/bootstrap.sh](../../bootstrap/bootstrap.sh) creates a custom role **Resource Lock Operator (\<workload\>)** with `Microsoft.Authorization/locks/read`, `write` and `delete` on the subscription, and assigns it to the GitHub identity.
- [modules/alerts](../../modules/alerts/) gains a `resource-lock-delete` rule, so removing a lock (by anyone, including the pipeline) is emailed to Owners.

## Consequences

- Deleting anything in prod now takes two deliberate steps, and the first one sends an email.
- **A planned change that deletes or replaces a prod resource fails with `ScopeLocked`** while the lock is on. This includes child resources such as an NSG rule, a diagnostic setting or a Key Vault role assignment. The runbook describes lifting the lock in one pull request and making the change, with the lock back on, in the next. That friction is the point: removing things from prod should be a visible decision.
- The pipeline identity can remove locks too, so the lock protects against mistakes and hand changes, not against someone who can merge to `main`. Branch protection (ADR 0023) and the required prod reviewer (ADR 0022) cover that path.
- Runs of the bootstrap from before this step need one more run, or the prod apply fails with `AuthorizationFailed` on `locks/write`.
- Follow-up: if replacements in prod become common, consider a `lock_exempt` list per environment instead of lifting the whole lock.
