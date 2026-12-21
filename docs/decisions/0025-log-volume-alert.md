# 0025. Warn before the Log Analytics daily cap drops logs

- Status: Accepted
- Date: 2026-12-18

## Context

ADR 0008 put a daily cap on each workspace to stay inside the free 5 GB a month. The cap works, but silently: when it is reached, Azure drops everything sent to the workspace until the daily reset hour, including the Key Vault audit log. A noisy NSG, or someone making noise on purpose, could blind the audit trail and nobody would know.

Options considered:

- **Metric alert.** Cheapest, but the workspace has no metric for bytes. `Ingestion Volume` counts records, and records vary in size.
- **Log search alert on the `OverQuota` event.** Exact, but it fires after logs are already being dropped.
- **A query in the daily drift workflow.** Free, but runs once a day, so most floods would be over before it looks.
- **Log search alert on the `Usage` table at a percentage of the cap.** Warns before the loss. Billed per rule, about $0.50 a month at 15 minutes or slower.

## Decision

- [modules/log-analytics](../../modules/log-analytics/) gets an optional `volume_alert` input. The threshold is calculated from `daily_quota_gb`, so changing the cap moves the alert with it.
- The rule adds up billable MB over a rolling 24 hours, every hour, and fires above 80%. Hourly costs the same as every 15 minutes, and the `Usage` table is not updated often enough to justify checking faster.
- It is stateful: one email when it fires, one when it clears.
- It sends to the action group from ADR 0015, so Owners get it with no address in code.
- On in dev only, through `log_volume_alert_enabled`.

## Consequences

- The first alert in this repo that costs money, about $0.50 a month. The price comes from published list prices at the time of writing; check Cost analysis after a month.
- The rolling window does not line up with the cap's own day, so it can warn a few hours after a reset even though the new period is nearly empty. Early is the right way to be wrong here.
- `Usage` lags behind ingestion. A flood that fills the cap within an hour or two can still win the race.
- prod has no volume alert. Its action group would have to come from dev's state or be a second one, which is on the "Later" list. (Update: [ADR 0026](0026-shared-action-group-lookup.md) adds it to prod by looking up dev's action group by name.)
