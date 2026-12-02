# 0012. Static Web App (Free) as the sample workload, with content deployed by the pipeline

- Status: Accepted
- Date: 2026-12-01

## Context

The platform has guardrails, networking, logging and secrets but nothing running on it. A sample workload proves the deploy path end to end. It must cost nothing on a free account and must not need exceptions to the policies from ADR 0011 (allowed region, no public IPs on NICs).

Options considered:

- **Function App on the Consumption plan.** Free monthly grant of executions, but it needs a storage account (small cost, plus more firewall and key decisions) and Application Insights to be useful.
- **App Service Free (F1).** Limited to 60 CPU minutes a day, Linux F1 availability varies, and it needs an App Service plan.
- **Static Web App on the Free plan.** $0, no storage account, no plan, free HTTPS, global edge.

## Decision

- Use an **Azure Static Web App on the Free plan**, one per environment, in the `app` resource group, created by [modules/static-web-app](../../modules/static-web-app/).
- Put it in **eastus2**, because Static Web Apps are not offered in eastus. The root module adds the app's region to the allowed locations policy while the app is enabled, and the app `depends_on` the policy module so the wider policy is applied first.
- **Terraform creates the app; the pipeline uploads the content.** A `site` job in `deploy.yml` runs after apply (or when there was nothing to apply), reads the deployment token from Azure with the OIDC login, masks it, and uploads `app/` with `Azure/static-web-apps-deploy`. The app is not linked to GitHub from Azure, so no GitHub personal access token is stored anywhere.
- Security headers (CSP, HSTS, frame and content-type protections) are set in `app/staticwebapp.config.json`, so they are reviewed in pull requests like any other code.

## Consequences

- The allowed locations policy now allows two regions in dev's assignment. Anything else in eastus2 is also allowed; acceptable for a lab, and visible in the policy's description.
- Policy changes can take a few minutes to reach every Azure front end. If the first apply fails with `RequestDisallowedByPolicy` for the app, re-run the deploy workflow.
- The deployment token sits in Terraform state as a sensitive value. State is already protected (Entra ID access only, versioning), and the token can be reset at any time.
- The Free plan has no SLA, no private endpoints and no diagnostic logs. Moving to Standard is a one-line change (`static_web_app_sku`) at about $9 a month per app.
