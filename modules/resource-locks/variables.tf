# -----------------------------------------------------------------------------
# Inputs for the resource-locks module. See README.md for the full table.
# -----------------------------------------------------------------------------

variable "scopes" {
  description = "Map of key to the resource ID to lock, for example { core = \"/subscriptions/<guid>/resourceGroups/rg-plat-core-prod-eus-001\" }. Pass module.resource_groups.ids."
  type        = map(string)

  validation {
    condition     = length(var.scopes) > 0
    error_message = "scopes must contain at least one resource ID to lock."
  }

  validation {
    # A lock on the whole subscription would also block deleting the state
    # lease, budgets and alert rules, so this module only locks resource
    # groups or resources under them.
    condition     = alltrue([for id in values(var.scopes) : can(regex("^/subscriptions/[^/]+/resourceGroups/[^/]+", id))])
    error_message = "Each scope must be a resource group ID or a resource ID inside a resource group (/subscriptions/<guid>/resourceGroups/<name>...)."
  }
}

variable "lock_level" {
  description = "CanNotDelete blocks deletes and allows reads and changes. ReadOnly is not allowed here, because it also blocks the POST calls the pipeline needs, such as reading the Static Web App deployment token."
  type        = string
  default     = "CanNotDelete"

  validation {
    condition     = var.lock_level == "CanNotDelete"
    error_message = "lock_level must be CanNotDelete. ReadOnly would break deployments (see README.md)."
  }
}

variable "name" {
  description = "Name of every lock, shown in the portal under Settings > Locks. Unique per scope, so the same name on each group is fine."
  type        = string
  default     = "cannot-delete"

  validation {
    # Azure rule: 1 to 260 characters, none of < > * % & : \ ? / +
    condition     = can(regex("^[^<>*%&:\\\\?/+]{1,260}$", var.name))
    error_message = "name must be 1 to 260 characters and must not contain < > * % & : \\ ? / or +."
  }
}

variable "notes" {
  description = "Text shown next to the lock in the portal. Tell the reader why the lock is there and how to lift it."
  type        = string
  default     = "Managed by Terraform (azure-platform-iac). Blocks deletes in this resource group. To remove: set resource_group_locks_enabled = false in the environment's tfvars and apply. See docs/runbook.md."

  validation {
    condition     = length(var.notes) <= 512
    error_message = "notes must be at most 512 characters."
  }
}
