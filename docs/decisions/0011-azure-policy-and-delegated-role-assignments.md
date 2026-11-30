# 0011. Built-in Azure Policy assignments in code, and a pipeline that may grant only Key Vault roles

- Status: Accepted
- Date: 2026-11-30

## Context

Naming, tagging and region choices so far are conventions in Terraform code. Anything created outside Terraform (the portal, the CLI, another tool) ignores them. A landing zone needs guardrails that Azure itself enforces on every request, whoever makes it.

Two permission gaps also blocked parts of the roadmap:

1. The pipeline identity has Contributor, which cannot create policy assignments (`Microsoft.Authorization/policyAssignments/write`).
2. Contributor cannot create role assignments either, so Key Vault access had to be granted by hand (ADR 0010).

## Decision

- **Built-in policy definitions only.** Assign Microsoft's built-in definitions (allowed locations, allowed locations for resource groups, require a tag on resources, require a tag on resource groups, network interfaces should not have public IPs) instead of writing custom policy JSON. They are maintained by Microsoft, well documented and familiar to auditors. Their GUIDs are fixed across tenants, so they are written in [modules/policy](../../modules/policy/main.tf) instead of looked up.
- **Individual assignments, not an initiative.** One assignment per rule and per tag keeps each compliance result readable in the portal and lets each one be enforced or exempted on its own. With five tags this is 13 assignments; an initiative (policy set) is the next step if the list grows.
- **Subscription scope, owned by dev.** There is no management group in a free account, and both environments share one subscription, so the assignments are created once, by the environment that also owns the budget and activity log.
- **Audit first for tags.** Location and NIC public IP rules deny from day one, because nothing in the platform breaks them. Tag rules start with `enforce = false` (DoNotEnforce): non-compliant resources are listed, nothing is blocked. Azure creates some resources itself without our tags (for example `NetworkWatcherRG` when the first VNet is created), so denying immediately would break those silently. The owner turns on enforcement with `policy_require_tags_enforced = true` once the compliance view is clean, and excludes anything that cannot be tagged with `not_scopes`.
- **Narrow extra roles for the pipeline.** The bootstrap adds `Resource Policy Contributor` and `Role Based Access Control Administrator` with an ABAC condition that only allows granting or removing the nine built-in Key Vault roles. The Key Vault module validates the same list, so a wrong role fails at plan time and, if the code were changed, again at apply time. This replaces the manual grant in ADR 0010.

## Consequences

- Creating a resource outside the allowed region, or a NIC with a public IP, now fails for everyone, including subscription Owners using the portal. A new region needs a change to `policy_allowed_locations` and a reviewed pull request.
- A compromised pipeline could change policy assignments or grant itself Key Vault data roles. It still cannot grant Owner, Contributor or User Access Administrator. The production environment approval remains the main control on what is applied.
- Subscriptions bootstrapped before this step must run the bootstrap script again to get the new roles; until then the deploy apply fails with `AuthorizationFailed` on the policy assignments.
- Policy evaluation of existing resources takes up to 30 minutes after an assignment is created; new requests are checked immediately.
- Assignments are free. Checking compliance in the portal (Policy > Compliance) needs the `Microsoft.PolicyInsights` resource provider, which the provider block now registers.
