# -----------------------------------------------------------------------------
# Inputs for the policy module. See README.md for the full table.
# -----------------------------------------------------------------------------

variable "subscription_id" {
  description = "Full resource ID of the subscription the policies are assigned to, in the form /subscriptions/<guid>. Pass data.azurerm_subscription.current.id so no ID is written in code."
  type        = string

  validation {
    condition     = can(regex("^/subscriptions/[0-9a-fA-F-]{36}$", var.subscription_id))
    error_message = "subscription_id must look like /subscriptions/<guid>."
  }
}

variable "name_prefix" {
  description = "Prefix for every assignment name, for example \"plat\" gives plat-allowed-locations. Keeps this platform's assignments easy to find next to anyone else's."
  type        = string
  default     = "plat"

  validation {
    condition     = can(regex("^[a-z0-9]{2,10}$", var.name_prefix))
    error_message = "name_prefix must be 2 to 10 lowercase letters or digits."
  }
}

variable "allowed_locations" {
  description = "Azure regions where resources and resource groups may be created, for example [\"eastus\"]. Global resources (DNS zones, budgets) are always allowed by the built-in policy."
  type        = list(string)

  validation {
    condition     = length(var.allowed_locations) > 0 && alltrue([for l in var.allowed_locations : can(regex("^[a-z0-9]+$", l))])
    error_message = "allowed_locations needs at least one region, written as Azure names such as \"eastus\" (lowercase, no spaces)."
  }
}

variable "allowed_locations_effect" {
  description = "Effect of the allowed locations policies: Deny blocks the request, Audit only reports it, Disabled turns it off."
  type        = string
  default     = "Deny"

  validation {
    condition     = contains(["Audit", "Deny", "Disabled"], var.allowed_locations_effect)
    error_message = "allowed_locations_effect must be Audit, Deny or Disabled."
  }
}

variable "required_tag_keys" {
  description = "Tag keys every resource and resource group must carry. Pass module.naming.required_tag_keys so policy and naming always agree."
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for t in var.required_tag_keys : can(regex("^[a-z0-9-]{1,30}$", t))])
    error_message = "Each required tag key must be 1 to 30 lowercase letters, digits or hyphens (it becomes part of an assignment name)."
  }
}

variable "require_tags_enforced" {
  description = "false (default) assigns the require-tag policies in audit mode (DoNotEnforce): missing tags show as non-compliant but nothing is blocked. Set true to deny untagged resources once compliance is clean."
  type        = bool
  default     = false
}

variable "deny_nic_public_ip_enabled" {
  description = "Assign the built-in policy that denies network interfaces with a public IP, so no VM can be exposed directly to the internet."
  type        = bool
  default     = true
}

variable "not_scopes" {
  description = "Resource IDs (resource groups or resources) excluded from every assignment, for example a resource group that a Microsoft service creates without tags."
  type        = list(string)
  default     = []
}
