# -----------------------------------------------------------------------------
# Inputs for the static-web-app module. See README.md for the full table.
# -----------------------------------------------------------------------------

variable "name" {
  description = "Static Web App name, for example stapp-plat-dev-eus-001. Pass module.naming.names.static_web_app."
  type        = string

  validation {
    # Azure allows 2-40 letters, digits and hyphens for staticSites.
    condition     = can(regex("^[a-zA-Z0-9][a-zA-Z0-9-]{0,38}[a-zA-Z0-9]$", var.name))
    error_message = "name must be 2 to 40 letters, digits or hyphens, and must not start or end with a hyphen."
  }
}

variable "resource_group_name" {
  description = "Resource group for the app. Pass module.resource_groups.names[\"app\"]."
  type        = string
}

variable "location" {
  description = "Region for the app's management resource. Static Web Apps only exist in a few regions (the site itself is served worldwide from Azure's edge), and East US is not one of them."
  type        = string
  default     = "eastus2"

  validation {
    # Regions that offer Microsoft.Web/staticSites. Check the current list with:
    #   az provider show --namespace Microsoft.Web --query "resourceTypes[?resourceType=='staticSites'].locations" -o tsv
    condition     = contains(["westus2", "centralus", "eastus2", "westeurope", "eastasia"], var.location)
    error_message = "location must be a Static Web Apps region: westus2, centralus, eastus2, westeurope or eastasia."
  }
}

variable "sku" {
  description = "Plan: Free ($0, 100 GB bandwidth a month, no SLA) or Standard (about $9 a month per app, adds SLA, private endpoints and managed identity)."
  type        = string
  default     = "Free"

  validation {
    condition     = contains(["Free", "Standard"], var.sku)
    error_message = "sku must be Free or Standard."
  }
}

variable "preview_environments_enabled" {
  description = "Allow staging (preview) environments for pull requests. Off by default: this platform deploys the site only from main, and a preview URL is public."
  type        = bool
  default     = false
}

variable "tags" {
  description = "Tags for the app. Pass module.naming.tags."
  type        = map(string)

  validation {
    condition     = alltrue([for t in ["environment", "owner", "cost-center"] : contains(keys(var.tags), t)])
    error_message = "tags must include environment, owner and cost-center (pass module.naming.tags)."
  }
}
