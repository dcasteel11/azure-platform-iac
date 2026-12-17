# -----------------------------------------------------------------------------
# Inputs for the alerts module
# -----------------------------------------------------------------------------

variable "resource_group_name" {
  description = "Resource group that holds the action group and the alert rules, for example the core group. The alerts still watch the whole subscription."
  type        = string
}

variable "subscription_id" {
  description = "Full resource ID of the subscription to watch, in the form /subscriptions/<guid>. Pass data.azurerm_subscription.current.id so no ID is written in code."
  type        = string

  validation {
    condition     = can(regex("^/subscriptions/[0-9a-fA-F-]{36}$", var.subscription_id))
    error_message = "subscription_id must look like /subscriptions/<guid>."
  }
}

variable "action_group_name" {
  description = "Action group name, for example module.naming.names.action_group (ag-plat-dev-eus-001)."
  type        = string
}

variable "action_group_short_name" {
  description = "Short name shown as the sender in alert emails and texts. 1 to 12 characters."
  type        = string
  default     = "plat-alerts"

  validation {
    condition     = length(var.action_group_short_name) >= 1 && length(var.action_group_short_name) <= 12
    error_message = "action_group_short_name must be 1 to 12 characters (an Azure limit)."
  }
}

variable "name_suffix" {
  description = "Added to every alert rule name: alert-<key>-<name_suffix>, for example alert-role-assignment-write-plat-dev-eus-001."
  type        = string
}

variable "enabled" {
  description = "Turn the alert rules on or off without deleting them, for example during a planned change that would trigger many emails."
  type        = bool
  default     = true
}

variable "contact_roles" {
  description = "Built-in Azure roles whose members on the subscription are emailed: Owner, Contributor, Monitoring Contributor or Monitoring Reader. The default reaches the account owner with no email address in code."
  type        = list(string)
  default     = ["Owner"]

  validation {
    condition     = alltrue([for r in var.contact_roles : contains(["Owner", "Contributor", "Monitoring Contributor", "Monitoring Reader"], r)])
    error_message = "contact_roles can only hold Owner, Contributor, Monitoring Contributor or Monitoring Reader."
  }
}

variable "contact_emails" {
  description = "Optional extra email addresses. Marked sensitive so they never show in plan output or CI logs. Pass them in at run time, not in committed files."
  type        = list(string)
  default     = []
  sensitive   = true
}

variable "administrative_operations" {
  description = <<-EOT
    Activity log operations that send an alert when they succeed, keyed by a
    short label used in the alert name. operation_name is the Azure operation,
    as shown in the "Operation name" column of the activity log JSON. Azure
    allows 100 activity log alerts per subscription.
  EOT
  type = map(object({
    operation_name = string
    description    = string
  }))
  default = {
    role-assignment-write = {
      operation_name = "Microsoft.Authorization/roleAssignments/write"
      description    = "An Azure role was granted. Check who received which role, and on what scope."
    }
    role-assignment-delete = {
      operation_name = "Microsoft.Authorization/roleAssignments/delete"
      description    = "An Azure role assignment was removed."
    }
    policy-assignment-delete = {
      operation_name = "Microsoft.Authorization/policyAssignments/delete"
      description    = "An Azure Policy assignment was deleted, so a guardrail may be off."
    }
    policy-exemption-write = {
      operation_name = "Microsoft.Authorization/policyExemptions/write"
      description    = "An Azure Policy exemption was created or changed, so a guardrail no longer applies to some resources."
    }
    key-vault-delete = {
      operation_name = "Microsoft.KeyVault/vaults/delete"
      description    = "A Key Vault was deleted. It can be recovered until soft delete runs out."
    }
    nsg-rule-write = {
      operation_name = "Microsoft.Network/networkSecurityGroups/securityRules/write"
      description    = "An NSG rule was created or changed, so network access may have opened up."
    }
    nsg-rule-delete = {
      operation_name = "Microsoft.Network/networkSecurityGroups/securityRules/delete"
      description    = "An NSG rule was deleted."
    }
    resource-lock-delete = {
      operation_name = "Microsoft.Authorization/locks/delete"
      description    = "A resource lock was removed, so the resources it protected can be deleted again. Expected only during a planned change (docs/runbook.md)."
    }
    defender-plan-write = {
      operation_name = "Microsoft.Security/pricings/write"
      description    = "A Defender for Cloud plan was changed. A plan on the Standard tier is billed per resource it protects."
    }
  }

  validation {
    condition     = alltrue([for k, op in var.administrative_operations : can(regex("^[A-Za-z0-9.]+/.+/(write|delete|action)$", op.operation_name))])
    error_message = "operation_name must look like Microsoft.<Provider>/<type>/write, /delete or /action."
  }

  validation {
    condition     = alltrue([for k in keys(var.administrative_operations) : can(regex("^[a-z0-9-]{1,40}$", k))])
    error_message = "Keys must be 1 to 40 lowercase letters, digits or hyphens, because they become part of the alert name."
  }
}

variable "service_health_events" {
  description = "Service Health event types that send an alert: Incident, Maintenance, Informational, ActionRequired or Security. An empty list creates no Service Health alert."
  type        = list(string)
  default     = ["Incident", "ActionRequired", "Security"]

  validation {
    condition     = alltrue([for e in var.service_health_events : contains(["Incident", "Maintenance", "Informational", "ActionRequired", "Security"], e)])
    error_message = "service_health_events can only hold Incident, Maintenance, Informational, ActionRequired or Security."
  }
}

variable "tags" {
  description = "Tags for the action group and alert rules, for example module.naming.tags."
  type        = map(string)
  default     = {}
}
