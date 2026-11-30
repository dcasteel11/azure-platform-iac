# -----------------------------------------------------------------------------
# Azure Policy assignments for the subscription
#
# Azure Policy checks every create and update request against rules before
# Azure carries it out. A "definition" is the rule, an "assignment" applies a
# definition to a scope (here the whole subscription). This module only uses
# Microsoft's built-in definitions, so there is no custom policy JSON to
# maintain; it assigns them with the right parameters.
#
# Each built-in definition has a fixed GUID that is the same in every tenant.
# They are written out here instead of looked up with a data source, so a plan
# needs no extra API call and the tests can run without Azure. Look any of
# them up in the portal (Policy > Definitions) or with:
#   az policy definition show --name <guid>
# -----------------------------------------------------------------------------

locals {
  builtin = {
    allowed_locations    = "/providers/Microsoft.Authorization/policyDefinitions/e56962a6-4747-49cd-b67b-bf8b01975c4c" # Allowed locations
    allowed_rg_locations = "/providers/Microsoft.Authorization/policyDefinitions/e765b5de-1225-4ba3-bd56-1ac6695af988" # Allowed locations for resource groups
    require_tag          = "/providers/Microsoft.Authorization/policyDefinitions/871b6d14-10aa-478d-b590-94f262ecfa99" # Require a tag on resources
    require_rg_tag       = "/providers/Microsoft.Authorization/policyDefinitions/96670d01-0a4d-4649-9c89-2d3abc0a5025" # Require a tag on resource groups
    deny_nic_public_ip   = "/providers/Microsoft.Authorization/policyDefinitions/83a86a26-fd1f-447c-b59d-e51f44264114" # Network interfaces should not have public IPs
  }

  locations_text = join(", ", var.allowed_locations)

  # Location and network guardrails. "enabled" lets one input switch an
  # assignment off without changing the shape of the map.
  fixed_assignments = {
    "allowed-locations" = {
      enabled              = true
      policy_definition_id = local.builtin.allowed_locations
      display_name         = "Allowed locations"
      description          = "Resources may only be created in ${local.locations_text}. Keeps data and cost in known regions."
      parameters = jsonencode({
        listOfAllowedLocations = { value = var.allowed_locations }
        effect                 = { value = var.allowed_locations_effect }
      })
      enforce = true
      message = "Resources in this subscription must be in one of: ${local.locations_text}."
    }
    "allowed-locations-rg" = {
      enabled              = true
      policy_definition_id = local.builtin.allowed_rg_locations
      display_name         = "Allowed locations for resource groups"
      description          = "Resource groups may only be created in ${local.locations_text}. A resource group's location is where its metadata is stored."
      parameters = jsonencode({
        listOfAllowedLocations = { value = var.allowed_locations }
        effect                 = { value = var.allowed_locations_effect }
      })
      enforce = true
      message = "Resource groups in this subscription must be in one of: ${local.locations_text}."
    }
    "deny-nic-public-ip" = {
      enabled              = var.deny_nic_public_ip_enabled
      policy_definition_id = local.builtin.deny_nic_public_ip
      display_name         = "Network interfaces should not have public IPs"
      description          = "No network interface may have a public IP. Inbound internet traffic must come through a managed entry point instead of straight to a VM."
      parameters           = null
      enforce              = true
      message              = "Network interfaces must not have a public IP. Use a load balancer, Bastion or a private endpoint instead."
    }
  }

  # One assignment per required tag for resources, and one for resource
  # groups. The built-in definitions take a single tag name each.
  resource_tag_assignments = {
    for tag in var.required_tag_keys : "require-tag-${tag}" => {
      enabled              = true
      policy_definition_id = local.builtin.require_tag
      display_name         = "Require tag '${tag}' on resources"
      description          = "Every resource must carry the '${tag}' tag, so cost and ownership can be traced."
      parameters           = jsonencode({ tagName = { value = tag } })
      enforce              = var.require_tags_enforced
      message              = "Add the '${tag}' tag. Terraform resources get it from modules/naming."
    }
  }

  resource_group_tag_assignments = {
    for tag in var.required_tag_keys : "require-rg-tag-${tag}" => {
      enabled              = true
      policy_definition_id = local.builtin.require_rg_tag
      display_name         = "Require tag '${tag}' on resource groups"
      description          = "Every resource group must carry the '${tag}' tag, so cost and ownership can be traced."
      parameters           = jsonencode({ tagName = { value = tag } })
      enforce              = var.require_tags_enforced
      message              = "Add the '${tag}' tag to the resource group. Terraform resource groups get it from modules/naming."
    }
  }

  assignments = {
    for key, a in merge(local.fixed_assignments, local.resource_tag_assignments, local.resource_group_tag_assignments) :
    key => a if a.enabled
  }
}

resource "azurerm_subscription_policy_assignment" "this" {
  for_each = local.assignments

  # For example plat-allowed-locations. Must be unique in the subscription and
  # at most 64 characters (checked by the precondition below).
  name                 = "${var.name_prefix}-${each.key}"
  subscription_id      = var.subscription_id
  policy_definition_id = each.value.policy_definition_id
  display_name         = each.value.display_name
  description          = each.value.description
  parameters           = each.value.parameters
  not_scopes           = var.not_scopes

  # enforce = false is "DoNotEnforce" in the portal: the policy is evaluated
  # and non-compliant resources are listed, but no request is denied. It is
  # the safe way to roll out a new rule: watch first, then enforce.
  enforce = each.value.enforce

  # Shown to whoever is blocked, so the error explains how to fix it.
  non_compliance_message {
    content = each.value.message
  }

  metadata = jsonencode({
    category  = "azure-platform-iac"
    managedBy = "terraform"
  })

  lifecycle {
    precondition {
      condition     = length("${var.name_prefix}-${each.key}") <= 64
      error_message = "Policy assignment name ${var.name_prefix}-${each.key} is longer than 64 characters. Use a shorter name_prefix or tag key."
    }
  }
}
