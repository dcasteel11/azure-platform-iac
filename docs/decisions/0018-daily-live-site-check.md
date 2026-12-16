# 0018. Run the site smoke test every day, with one self-closing issue

- Status: Accepted
- Date: 2026-12-09

## Context

ADR 0017 added a smoke test of the live Static Web App after every upload. Between deploys nothing checks the site: a security header removed by hand, the app deleted, or a change on the Azure side would go unnoticed until the next deploy, which on a quiet repo can be weeks. The drift check (ADR 0013) notices some of these, but only when they show up as a Terraform change: headers live in `app/staticwebapp.config.json`, which Terraform does not manage, and the site can be broken while every resource looks the same.

Options considered:

- **Azure Monitor availability test (standard web test).** Built for this, but billed per test run, and it cannot compare every header with the config file.
- **A separate scheduled workflow.** Clear, but a third copy of the Azure login and init steps, and a second schedule to keep alive.
- **A second job in the daily drift workflow.** Reuses the schedule, the `check` job and the OIDC login; runs in parallel with the drift job.

## Decision

- `drift.yml` gets a `live site check` job that needs only the `check` job, not the drift job, so a failed plan cannot hide a broken site and a broken site cannot hide drift.
- It reads `static_web_app_url` from the dev state (init with the real backend, no plan, so it never waits on the state lock) and runs `scripts/smoke-test.sh` with the config on `main`. No URL in state means a notice and a green run.
- Three rounds 20 seconds apart instead of eight rounds 15 seconds apart: there is no fresh upload to wait for, but one network blip should not open an issue.
- On failure it opens one issue labelled `site` with the result table, or comments on the open one, and **fails the run** so GitHub also sends its failed-run email. A broken public site is more urgent than drift, which only warns.
- On a pass it closes any open `site` issue.
- The issue holds the site URL and the check table. Both are public by design (anyone can request the site), so nothing secret goes into the public repo.

## Consequences

- A broken site is found within a day, with a short history of failures in one issue.
- $0: GitHub Actions minutes on a public repo, no Azure cost.
- A merged change to `staticwebapp.config.json` that is still waiting for approval makes the check fail until it is applied, because the test reads the config from `main`. The issue text says so.
- The login and init steps now appear in three jobs across two workflows. A shared composite action is on the roadmap.
- Only dev is checked, like the drift check, until the pipeline deploys prod.
