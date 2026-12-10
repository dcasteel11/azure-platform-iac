# Documentation

This folder holds the written side of the platform. Docs are added alongside the code they describe.

| Document | Purpose | Status |
|----------|---------|--------|
| [getting-started.md](getting-started.md) | From a new Azure free account to a first deploy: bootstrap, GitHub secrets and variables, approval gate, checks | Done |
| [architecture.md](architecture.md) | What is deployed, identity and access, pipelines, and the development to publish workflow, with Mermaid diagrams | Done |
| [runbook.md](runbook.md) | Deploy, roll back, respond to drift, budget and pipeline alerts, clear a stuck lock, destroy | Done |
| [decisions/](decisions/README.md) | Architecture Decision Records (ADRs): one short file per significant choice | Ongoing |

New here? Read them in that order.

## Conventions

- Plain Markdown so docs render on GitHub and diff cleanly in pull requests.
- Diagrams use Mermaid, which GitHub renders natively.
- No subscription IDs, tenant IDs, secrets or personal data in any doc.
- Docs change in the same pull request as the code they describe.
- CI checks every relative link and `#anchor` in every Markdown file (`docs links` job, see [ADR 0014](decisions/0014-docs-as-code.md)). Run the same check locally with `lychee --offline --include-fragments './**/*.md'`.
