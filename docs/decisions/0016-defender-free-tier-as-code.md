# 0016. Defender for Cloud plans pinned to Free in code

- Status: Accepted
- Date: 2026-12-07

## Context

Microsoft Defender for Cloud is on for every subscription. Its free tier (Foundational CSPM) gives a secure score and security recommendations. Its paid plans add threat detection and are billed per protected resource. Anyone with Contributor on the subscription can switch a paid plan on in the portal, and nothing in the platform would notice: the budget (ADR 0006) only reacts after money is spent, and the drift check (ADR 0013) only sees resources Terraform manages.

Options considered:

- **Leave Defender out of code.** Nothing to maintain, but a paid plan can run unnoticed until the budget email.
- **Turn on paid plans.** The right choice for a real production platform, but it breaks the free-account goal of this lab.
- **Write every plan into code with tier Free.** The tier becomes part of state, so a change made by hand is drift, and the next apply reverts it.
- **A custom Azure Policy that denies paid tiers.** Possible, but it needs a custom definition, and the built-in Defender policies work the other way (they switch plans on).

## Decision

- A new module, `modules/defender`, manages one `azurerm_security_center_subscription_pricing` per plan, all on `Free` by default.
- A plan set to `Standard` fails the plan unless `allow_paid_plans = true` is also set, so starting a bill takes two deliberate changes in a reviewed pull request.
- The step 14 alerts gain a `defender-plan-write` rule on `Microsoft.Security/pricings/write`, so a change made by hand is emailed within minutes instead of waiting for the daily drift check.
- dev owns the plans (`defender_free_tier_enabled = true`) and prod does not, because plans are set per subscription.
- `Microsoft.Security` is added to the resource providers that Terraform and the pipeline register.

## Consequences

- A paid plan switched on by hand is reported (drift issue and email) and reverted by the next approved apply, at no cost.
- The first apply writes each plan once and sends one alert email per plan. Accepted as a one-time event.
- Moving to a paid plan later is a small, reviewed change: edit the map and set `allow_paid_plans`.
- Defender security contacts are not configured, because the free tier sends no threat alerts. Revisit with the first paid plan.
