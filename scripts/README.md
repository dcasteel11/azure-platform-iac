# scripts

Helper scripts used by the pipelines. They are plain Bash with `curl` and `jq`, so they also run on your own machine.

## smoke-test.sh

Checks the live Static Web App after every deploy. A finished upload only proves the files arrived; the smoke test proves the site actually works the way the config says it should.

### What it checks

| Check | Pass when |
|-------|-----------|
| Home page | `GET /` answers HTTP 200 |
| Security headers | every header in `globalHeaders` of [app/staticwebapp.config.json](../app/staticwebapp.config.json) is in the response with exactly the configured value |
| Custom 404 | a random missing path answers 404 with [app/404.html](../app/404.html), so the `responseOverrides` rewrite works |
| HTTPS redirect | `http://` answers 301, 302, 307 or 308 with a `Location` starting `https://` (skipped when the site URL itself is `http://`, as in the local tests) |

The headers are read from the config file, not copied into the script, so the config stays the single source of truth: add a header there and it is tested on the next deploy with no change here.

### Inputs

| Input | Required | Default | Description |
|-------|----------|---------|-------------|
| `$1` | yes | | Site URL, for example the value of `terraform output -raw static_web_app_url` |
| `$2` | no | `app/staticwebapp.config.json` | Path to the Static Web App config |
| `SMOKE_ATTEMPTS` | no | `8` | Rounds before giving up |
| `SMOKE_WAIT` | no | `15` | Seconds between rounds |

### Outputs

- Exit code `0` all checks passed, `1` a check still failed after every round, `2` usage error (no URL, missing or invalid config).
- One `PASS` or `FAIL` line per check in the log.
- In GitHub Actions (`GITHUB_STEP_SUMMARY` set), a result table on the run page.

### Usage

```bash
# Against your deployed dev site (after terraform init with the real backend)
scripts/smoke-test.sh "$(terraform output -raw static_web_app_url)"

# One quick round, no retries
SMOKE_ATTEMPTS=1 scripts/smoke-test.sh https://<name>.azurestaticapps.net
```

In the pipeline it is the last step of the `deploy site` job in [deploy.yml](../.github/workflows/deploy.yml). It also runs every day in the `live site check` job of [drift.yml](../.github/workflows/drift.yml) with `SMOKE_ATTEMPTS=3` and `SMOKE_WAIT=20`; there the result table is also posted to an issue labelled `site` when a check fails (see [ADR 0018](../docs/decisions/0018-daily-live-site-check.md)).

### Design notes

- **Retries.** A new upload can take a short while to reach every edge node, so a failed round is retried for about two minutes before the job fails. A real problem still fails; it just fails two minutes later.
- **Exact values.** A weaker `Content-Security-Policy` is a security regression even though the header is present, so values are compared exactly, not just checked for presence.
- **Repeated headers.** If the platform also sends a header (for example its own `Strict-Transport-Security`), the check passes as long as one of the values matches the config.
- **Random 404 path.** A new path each run, so no cache can answer with an old page.
- **No secrets.** The script only makes anonymous GET requests to the public site.

## tests/

[tests/test-smoke-test.sh](tests/test-smoke-test.sh) runs the smoke test against [tests/fake_site.py](tests/fake_site.py), a small local stand-in for the Static Web App (Python standard library only). The fake can break one thing on purpose, and the test expects:

| Fake site mode | Smoke test must |
|----------------|-----------------|
| `good` | pass |
| `duplicate` (HSTS sent twice) | pass |
| `missing-header` (no X-Frame-Options) | fail |
| `wrong-value` (weaker CSP) | fail |
| `default-404` (plain 404 page) | fail |
| nothing listening (site down) | fail |
| no URL given | exit 2 |

A smoke test that never fails gives false confidence, so the failing cases matter most. CI runs these tests and `shellcheck` in the `smoke test script` job.

```bash
scripts/tests/test-smoke-test.sh
shellcheck scripts/*.sh scripts/tests/*.sh
```
