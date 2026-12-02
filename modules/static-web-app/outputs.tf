# -----------------------------------------------------------------------------
# Outputs of the static-web-app module.
#
# The deployment token (api_key) is deliberately not an output. Anything in an
# output is printed by "terraform output" and easy to leak into logs. The
# pipeline reads the token straight from Azure when it needs it.
# -----------------------------------------------------------------------------

output "id" {
  description = "Resource ID of the Static Web App."
  value       = azurerm_static_web_app.this.id
}

output "name" {
  description = "Name of the Static Web App, used by the pipeline to fetch the deployment token."
  value       = azurerm_static_web_app.this.name
}

output "default_host_name" {
  description = "Azure-generated host name, for example nice-sea-0a1b2c3d4.5.azurestaticapps.net."
  value       = azurerm_static_web_app.this.default_host_name
}

output "url" {
  description = "HTTPS URL of the site."
  value       = "https://${azurerm_static_web_app.this.default_host_name}"
}
