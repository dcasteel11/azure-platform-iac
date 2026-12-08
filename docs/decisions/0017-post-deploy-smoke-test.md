# 0017. Smoke test the live site after every deploy

- Status: Accepted
- Date: 2026-12-08

## Context

The `deploy site` job (ADR 0012) uploads `app/` to the Static Web App and goes green when the upload finishes. That proves the files arrived, not that the site works. The security headers in `app/staticwebapp.config.json` are the site's main security control, and a typo in that file, a platform change or an upload of the wrong folder would remove them silently: the pipeline stays green and nothing tells us.

Options considered:

- **Trust the upload.** No work, but the failure is invisible until someone looks at the headers by hand.
- **A third-party scanner** (for example an online security headers grade). Gives a score, but needs network access to an outside service, grades against its own opinion rather than our config, and can be rate limited.
- **Playwright or a browser test.** Heavier than needed for a static page with no JavaScript.
- **A short curl and jq script that compares the live site to our own config.** Small, no dependencies beyond what the runner has, and easy to read.

## Decision

- `scripts/smoke-test.sh` runs as the last step of the `deploy site` job. It checks the home page (200), every header in `globalHeaders` with its exact value, the custom 404 page and the HTTP to HTTPS redirect.
- The expected headers are read from `app/staticwebapp.config.json`, so the config is the single source of truth.
- A failed round is retried for about two minutes, then the job fails with a result table on the run page.
- The script has its own tests in CI: it runs against a local fake site and must pass on a correct site and fail on a missing header, a wrong value, the wrong 404 page and a site that is down. `shellcheck` lints it.

## Consequences

- A deploy that breaks the site or drops a header turns `main` red within minutes, with the failing check named.
- A real failure takes about two minutes longer to report because of the retries. Accepted, to avoid false alarms while new content spreads to the edge.
- The redirect check depends on the Static Web Apps platform behaviour (it redirects HTTP to HTTPS). If Microsoft changes that, the smoke test reports it, which is what we want.
- Follow-up: run the same script on a schedule (for example with the daily drift check) to catch a change made outside a deploy, and add a check for the custom domain once one is added.
