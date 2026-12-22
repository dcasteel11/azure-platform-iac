# 0027. Checkov blocks merges, with pinned checks and reasoned skips

- Status: Accepted
- Date: 2026-12-22

## Context

Since step 1, the `checkov` job in [ci.yml](../../.github/workflows/ci.yml) ran with `soft_fail: true`: it printed findings but never failed. The comment said to tighten it "once the baseline is clean". A scanner that cannot fail is a report nobody reads, and the `protect-main` ruleset (ADR 0023) already lists `checkov` as a required check, so the check was required but could never say no.

A scan with Checkov 3.4.15 on step 25 found 30 failures:

- 29 on [modules/defender](../../modules/defender/): every Defender plan "should be Standard". Keeping them on Free is the purpose of that module (ADR 0016), so these are accepted on purpose.
- 1 on [terraform-environment.yml](../../.github/workflows/terraform-environment.yml) (CKV2_GHA_1): the reusable workflow had no top-level `permissions`. It only ever got what deploy.yml granted, but the limit was not written in the file itself. A real gap, cheap to fix.

The action `bridgecrewio/checkov-action` also installs the latest Checkov on every run. Each Checkov release adds checks, so `main` could turn red with no code change, and the first person to notice would be whoever opens the next pull request.

## Decision

- **Hard fail.** The job fails on any failed check. With the ruleset, a finding now blocks the merge.
- **Settings in [.checkov.yaml](../../.checkov.yaml)** at the repository root. Checkov reads it by itself, so `checkov` on a laptop runs the same scan as CI.
- **Pinned version** in [.github/tools/requirements.txt](../../.github/tools/requirements.txt), installed with pip instead of the action. Dependabot (`pip`, `/.github/tools`) opens a pull request for each release, so new checks show up on that pull request, where they can be fixed or skipped before they reach `main`.
- **Skips live in the code**, on the one resource they are about, as `#checkov:skip=<ID>:<reason>`, never as a global `skip-check` list. A global skip would also hide the check on every resource written later. The 16 Defender check IDs are skipped on `azurerm_security_center_subscription_pricing.this` only.
- **Fix rather than skip** when the finding is real: `terraform-environment.yml` now declares `contents: read` and `id-token: write` at the top.
- **Results in code scanning.** The job also writes SARIF and uploads it to Security > Code scanning (category `checkov`), which adds annotations on pull requests and keeps a history. Skipped checks are removed from the SARIF before the upload: Checkov marks them as suppressed, but the first upload showed code scanning opening an alert for each one anyway (176), which would bury real findings. The accepted risks are listed in the code instead. Only this job gets `security-events: write`; uploads are skipped on pull requests from forks.

## Consequences

- An insecure setting cannot be merged by accident. Accepting one takes a skip comment with a reason, visible in the diff and in code review.
- Every skip is searchable: `grep -rn "checkov:skip" .` lists all accepted risks (21 today: 16 Defender, 4 Key Vault, 1 network).
- Checkov upgrades are a weekly Dependabot pull request instead of a silent change. Merging one may need a fix or a skip first.
- The Checkov summary counts each skipped Defender check once per plan (16 checks x 11 plans = 176), so "Skipped" is large. That is accounting, not 176 separate decisions.
- Code scanning on a public repository is free. On a private repository it needs GitHub Advanced Security; the upload step would then fail and should be removed.
- A run on the person's own computer needs Python and `pip install -r .github/tools/requirements.txt`. Checkov tries to reach `api0.prismacloud.io` for guideline links; when that is blocked it prints a warning and the scan still works.
