# 0014. Docs as code, with links checked in CI

- Status: Accepted
- Date: 2026-12-03

## Context

The platform now has twelve working steps, three workflows and thirteen ADRs. Someone new (or the owner, six months from now) needs three things that the module READMEs do not give on their own: a picture of the whole system, a procedure for when something goes wrong, and a path from an empty Azure account to a first deploy.

Docs kept in a wiki or a separate tool drift away from the code, because nobody reviews them in the same pull request. Docs in the repo drift too, more quietly: a file is renamed and a link in another file breaks, and nobody notices until a reader clicks it.

Options considered:

- **Wiki or external docs site.** Easy to edit, but not reviewed with the code and not versioned with it.
- **Markdown in the repo, no checks.** Reviewed with the code, but broken links pile up.
- **Markdown in the repo, with a link check in CI.** Reviewed with the code, and a broken internal link fails the build like a broken reference in Terraform.

## Decision

- Four top-level docs in `docs/`, each with one job:
  - `architecture.md` - what is deployed and how it connects, with Mermaid diagrams GitHub renders natively.
  - `runbook.md` - deploy, roll back, respond to alerts, destroy. Every procedure ends with how to tell it worked.
  - `getting-started.md` - from a new Azure free account to a first deploy.
  - `decisions/` - one ADR per significant choice, never rewritten, superseded by a newer ADR when a decision changes.
- A `docs` job in `ci.yml` runs [lychee](https://github.com/lycheeverse/lychee) in offline mode on every Markdown file. It checks that every relative link points to a file that exists and every `#anchor` points to a heading that exists. External links are skipped (`--offline`), so the check needs no network access, never fails because a third-party site is slow, and runs in seconds.
- The job blocks merge, like `terraform validate`.

## Consequences

- Renaming a file or a heading in a pull request now fails CI until every link to it is fixed.
- External links (Microsoft Learn, GitHub docs) are not checked. A scheduled online link check can be added later if they start to rot.
- Mermaid syntax is not checked in CI. GitHub shows a render error on the file page, so diagram changes need a look at the rendered file during review.
- Docs are updated in the same pull request as the code they describe. A step is not done until its README, the main README and, where it changes operations, the runbook are updated.
