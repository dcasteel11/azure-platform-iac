# -----------------------------------------------------------------------------
# Azure Static Web App (the platform's sample workload)
#
# A Static Web App serves HTML, CSS and JavaScript from Azure's global edge,
# with free HTTPS and a *.azurestaticapps.net host name. The Free plan costs
# nothing, which makes it a good first workload for a free account.
#
# Terraform only creates the empty app (the "infrastructure"). The site files
# in app/ are uploaded by the deploy pipeline after apply, using the app's
# deployment token. Keeping the two apart means a content change never needs
# a Terraform plan, and an infrastructure change never re-uploads the site.
# -----------------------------------------------------------------------------

resource "azurerm_static_web_app" "this" {
  name                = var.name
  resource_group_name = var.resource_group_name
  location            = var.location
  tags                = var.tags

  # Free and Standard are both the tier and the size.
  sku_tier = var.sku
  sku_size = var.sku

  # Preview environments give every pull request its own public URL. The
  # pipeline only deploys main, so they stay off unless asked for.
  preview_environments_enabled = var.preview_environments_enabled

  # Let staticwebapp.config.json (routes, security headers) in app/ change the
  # app's behaviour. This is how the headers in this repo get applied.
  configuration_file_changes_enabled = true

  # No repository_url or repository_token: the app is not linked to GitHub by
  # Azure (that would need a GitHub personal access token stored in Azure).
  # Instead the pipeline pushes content with a short-lived deployment token.

  lifecycle {
    # Each upload by Azure/static-web-apps-deploy records the source repo and
    # branch on the app. Terraform does not set them, so without this every
    # plan would try to clear them (and the drift check would flag them every
    # day), only for the next upload to set them again. They are metadata
    # written by the upload, not a link to GitHub, so Terraform leaves them.
    ignore_changes = [
      repository_url,
      repository_branch,
    ]
  }
}
