# 0015. Free activity log alerts for security changes and Service Health

- Status: Accepted
- Date: 2026-12-04

## Context

The platform records every control-plane change in the subscription activity log (ADR 0008), blocks some changes with Azure Policy (ADR 0011), and finds drift daily (ADR 0013). None of these tell anyone quickly when the riskiest changes happen: a role granted, a policy assignment deleted or exempted, a Key Vault deleted, or an NSG rule opened. The drift check only sees resources Terraform manages and runs once a day; a role assignment made in the portal on the subscription is not in state at all. Azure outages and security advisories also reach nobody unless someone opens Service Health.

Options considered:

- **Log search alerts on the Log Analytics workspace.** Flexible (KQL, can exclude the pipeline's own identity), but billed per rule per evaluation, and they depend on the workspace's daily cap not being hit.
- **Microsoft Sentinel.** The right tool at company scale, but paid per GB and far beyond a free-account lab.
- **Activity log alerts with an action group.** Free, near real time, one operation per rule, no query language. Cannot filter by "who" beyond an exact caller match.

## Decision

- A new module, `modules/alerts`, creates one action group and one activity log alert per watched operation, scoped to the subscription and matching only `Succeeded` events, plus one Service Health alert for incidents, required actions and security advisories.
- The action group emails subscription Owners through an Azure Resource Manager role receiver, so no address is in code. Extra addresses reuse the budget's optional `BUDGET_ALERT_EMAILS` secret.
- The watched operations are a variable with defaults, so adding one is a one-line change in a pull request.
- dev owns the alerts (`alerts_enabled = true`) and prod does not, like the budget and policy, because the rules cover the whole subscription.

## Consequences

- Security-relevant changes reach the owner within minutes, at no cost.
- Changes the pipeline makes on purpose (Key Vault role assignments, NSG rules) also send an email. This is accepted: the email is a prompt to confirm the change was expected. If the noise grows, move those rules to log search alerts that exclude the pipeline's identity.
- Role receivers do not reach group members, only direct assignees. Documented in the module README.
- The action group can be reused by later alerts, for example a workspace ingestion alert before the daily cap is hit (see ROADMAP).
