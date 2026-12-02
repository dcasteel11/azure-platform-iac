# static-web-app module

Creates an Azure Static Web App: the platform's sample workload. On the Free plan it costs nothing and gives a static site with HTTPS on a `*.azurestaticapps.net` host name, served from Azure's global edge.

The module creates only the app itself. The site content in [app/](../../app/) is uploaded separately by the `site` job in the deploy pipeline (see Design notes).

## Why a Static Web App

- **Free.** The Free plan includes 100 GB of bandwidth a month, free TLS certificates and up to 10 apps per subscription. Nothing to scale down or turn off.
- **No servers or network to manage.** There is no VM, no public IP and no NSG rule to open, so it fits the policy guardrails from step 10 without exceptions.
- **A real deployment target.** It exercises the full path: Terraform creates infrastructure, the pipeline ships content, headers and routes come from config in the repo.

## Inputs

| Name | Type | Default | Description |
|------|------|---------|-------------|
| `name` | string | required | App name, 2-40 letters, digits or hyphens. Pass `module.naming.names.static_web_app` |
| `resource_group_name` | string | required | Pass `module.resource_groups.names["app"]` |
| `location` | string | `"eastus2"` | One of `westus2`, `centralus`, `eastus2`, `westeurope`, `eastasia` (the regions that offer Static Web Apps) |
| `sku` | string | `"Free"` | `Free` or `Standard` (paid, adds SLA, private endpoints, managed identity) |
| `preview_environments_enabled` | bool | `false` | Public staging URLs per pull request |
| `tags` | map(string) | required | Must include `environment`, `owner` and `cost-center`. Pass `module.naming.tags` |

## Outputs

| Name | Description |
|------|-------------|
| `id` | Resource ID |
| `name` | App name, used by the pipeline to fetch the deployment token |
| `default_host_name` | Azure-generated host name |
| `url` | `https://<default_host_name>` |

The deployment token (`api_key`) is deliberately not an output.

## Usage

```hcl
module "static_web_app" {
  source = "./modules/static-web-app"

  name                = module.naming.names.static_web_app
  resource_group_name = module.resource_groups.names["app"]
  location            = "eastus2"
  tags                = module.naming.tags
}

output "site_url" {
  value = module.static_web_app.url
}
```

## Tests

```bash
cd modules/static-web-app
terraform init -backend=false
terraform test
```

`tests/static_web_app.tftest.hcl` uses a mock azurerm provider, so it needs no Azure account. It checks the Free plan, region and preview defaults, that Standard can be chosen, and that a region without Static Web Apps, an unknown plan, a bad name or missing tags are rejected at plan time.

## Design notes

- **Infrastructure and content are deployed separately.** Terraform owns the app; the pipeline uploads `app/` with the deployment token after apply. Linking the app to GitHub from Azure (`repository_url` and `repository_token`) would need a GitHub personal access token stored in Azure and would make Azure write a workflow file into the repo. The token-based upload keeps the pipeline in control and needs no long-lived GitHub credential.
- **`repository_url` and `repository_branch` are ignored.** Each upload records the source repo and branch on the app. Terraform never sets them, so the module ignores changes to them; otherwise every plan after an upload would try to clear them and the daily drift check would report them as drift.
- **The deployment token is read at deploy time.** The `site` job reads it with `az staticwebapp secrets list` using the pipeline's OIDC login, masks it, and uses it once. It is never stored as a GitHub secret, so there is nothing to rotate in GitHub. Terraform does keep it in state (as a sensitive attribute), which is one more reason the state account has shared keys off and access by Entra ID role only. Reset it with `az staticwebapp secrets reset-api-key` if it ever leaks.
- **Region.** The app's region only holds its management metadata; the site is served worldwide from the edge. East US is not an option, so this platform uses East US 2, and the root module adds that region to the allowed locations policy. The name keeps the platform's region code (`eus`) because the naming module names by home region.
- **No diagnostic settings.** Static Web Apps on the Free plan do not send logs to Log Analytics. Application Insights can be added for the optional managed API later.
- **Private access needs Standard.** Private endpoints and turning off public access are Standard-only features, so on Free the site is public by design. That is fine for public static content.
