# -----------------------------------------------------------------------------
# Root inputs
#
# Defaults describe a dev lab so "terraform plan" works with no tfvars file.
# Per-environment values live in environments/dev.tfvars and
# environments/prod.tfvars and are passed with -var-file. Detailed validation
# lives in modules/naming/variables.tf.
# -----------------------------------------------------------------------------

variable "workload" {
  description = "Short platform name used in every resource name (2 to 6 lowercase letters or digits)."
  type        = string
  default     = "plat"
}

variable "environment" {
  description = "Deployment environment: dev, test or prod."
  type        = string
  default     = "dev"
}

variable "location" {
  description = "Azure region for platform resources."
  type        = string
  default     = "eastus"
}

variable "instance" {
  description = "Three digit instance number."
  type        = string
  default     = "001"
}

variable "unique_suffix" {
  description = "Optional 0 to 4 lowercase letters or digits added to globally unique names (Key Vault). Empty means the first 4 characters of a SHA-256 hash of the subscription ID."
  type        = string
  default     = ""
}

variable "owner" {
  description = "Owning team, written to the owner tag. Use a team name, not personal data."
  type        = string
  default     = "platform-team"
}

variable "cost_center" {
  description = "Cost center or budget code, written to the cost-center tag."
  type        = string
  default     = "lab"
}

variable "extra_tags" {
  description = "Optional extra tags added to every resource."
  type        = map(string)
  default     = {}
}

variable "resource_group_purposes" {
  description = "Resource groups to create in this environment, one per purpose, for example [\"core\", \"app\"]."
  type        = list(string)
  default     = ["core", "app"]
}

variable "budget_enabled" {
  description = "Create the subscription budget. Set to false if your subscription offer does not support budgets."
  type        = bool
  default     = true
}

variable "budget_amount" {
  description = "Monthly spend limit for the subscription, in the billing currency. Alerts fire at 50% and 80% actual spend and at 100% forecast."
  type        = number
  default     = 10
}

variable "budget_contact_emails" {
  description = "Optional extra emails for budget alerts. Subscription Owners are always emailed. Set via TF_VAR_budget_contact_emails or the BUDGET_ALERT_EMAILS GitHub secret, never in a committed file."
  type        = list(string)
  default     = []
  sensitive   = true
}

variable "log_analytics_retention_days" {
  description = "Days the Log Analytics workspace keeps data. Up to 31 days is free."
  type        = number
  default     = 30
}

variable "log_analytics_daily_quota_gb" {
  description = "Daily ingestion cap for the workspace, in GB. The free 5 GB a month is shared by every workspace in the billing account, so the caps of all environments together should stay at or below 0.15 (see environments/*.tfvars). -1 removes the cap."
  type        = number
  default     = 0.15
}

variable "log_volume_alert_enabled" {
  description = "Email the alerts action group when a day of billable logs nears log_analytics_daily_quota_gb. Needs an action group: alerts_enabled = true in this environment, or alerts_owner_environment set to the environment that has it. About $0.50 a month."
  type        = bool
  default     = false

  validation {
    condition     = !var.log_volume_alert_enabled || var.alerts_enabled || var.alerts_owner_environment != ""
    error_message = "log_volume_alert_enabled needs an action group to email: set alerts_enabled = true, or set alerts_owner_environment to the environment that owns the alerts (for example \"dev\")."
  }
}

variable "log_volume_alert_percent" {
  description = "Percentage of the daily cap that triggers the log volume alert (10 to 95)."
  type        = number
  default     = 80
}

variable "activity_log_enabled" {
  description = "Send the subscription activity log to this environment's workspace. Subscription-wide, so enable it in one environment only."
  type        = bool
  default     = false
}

variable "hub_network" {
  description = "Address space and subnets of the hub VNet. Must not overlap any spoke or another environment."
  type = object({
    address_space = list(string)
    subnets = map(object({
      address_prefixes                  = list(string)
      service_endpoints                 = optional(list(string), [])
      private_endpoint_network_policies = optional(string, "Enabled")
    }))
  })
  default = {
    address_space = ["10.10.0.0/24"]
    subnets = {
      shared = { address_prefixes = ["10.10.0.0/26"] }
    }
  }
}

variable "spoke_networks" {
  description = "Spoke VNets keyed by role. Each key must also be in resource_group_purposes, because the spoke goes in that resource group."
  type = map(object({
    address_space = list(string)
    subnets = map(object({
      address_prefixes                  = list(string)
      service_endpoints                 = optional(list(string), [])
      private_endpoint_network_policies = optional(string, "Enabled")
    }))
  }))
  default = {
    app = {
      address_space = ["10.11.0.0/24"]
      subnets = {
        workload          = { address_prefixes = ["10.11.0.0/26"] }
        private-endpoints = { address_prefixes = ["10.11.0.64/26"] }
      }
    }
  }
}

variable "network_diagnostics_enabled" {
  description = "Send NSG logs to the environment's Log Analytics workspace."
  type        = bool
  default     = true
}

variable "key_vault_soft_delete_retention_days" {
  description = "Days a deleted Key Vault or secret can be recovered (7 to 90). Fixed once the vault exists."
  type        = number
  default     = 7
}

variable "key_vault_purge_protection_enabled" {
  description = "Block permanent deletion of the Key Vault until soft delete expires. Cannot be turned off once on."
  type        = bool
  default     = false
}

variable "key_vault_allowed_ip_rules" {
  description = "Public IPs or CIDR ranges allowed through the Key Vault firewall, for example your own IP. Set with TF_VAR_key_vault_allowed_ip_rules, never in a committed file."
  type        = list(string)
  default     = []
  sensitive   = true
}

variable "key_vault_role_assignments" {
  description = "Optional Key Vault role assignments, keyed by label, for example { owner = { principal_id = \"<object id>\", role_definition_name = \"Key Vault Secrets Officer\" } }. The pipeline can create them because the bootstrap gives it Role Based Access Control Administrator limited to Key Vault roles. Object IDs are passed at run time (the KEY_VAULT_ROLE_ASSIGNMENTS repository variable), never written in tfvars."
  type = map(object({
    principal_id         = string
    role_definition_name = string
    principal_type       = optional(string)
  }))
  default = {}
}

variable "key_vault_private_endpoint_enabled" {
  description = "Give the Key Vault a private endpoint in the hub and turn off its public endpoint. Costs about $8 a month."
  type        = bool
  default     = false
}

variable "key_vault_private_endpoint_subnet" {
  description = "Key of the subnet for the Key Vault private endpoint in module.network.subnet_ids, in \"role/subnet\" form."
  type        = string
  default     = "hub/shared"
}

variable "policy_enabled" {
  description = "Assign the Azure Policy guardrails to the subscription. Policy assignments cover the whole subscription, so only one environment should own them (dev in this lab)."
  type        = bool
  default     = true
}

variable "policy_allowed_locations" {
  description = "Regions allowed by the allowed locations policies. Empty means only var.location."
  type        = list(string)
  default     = []
}

variable "policy_require_tags_enforced" {
  description = "false: the require-tag policies only report untagged resources (audit). true: they deny them. Turn on after the compliance view shows nothing unexpected."
  type        = bool
  default     = false
}

variable "static_web_app_enabled" {
  description = "Create the sample workload, an Azure Static Web App in the app resource group."
  type        = bool
  default     = true
}

variable "static_web_app_location" {
  description = "Region for the Static Web App. East US has no Static Web Apps, so the default is eastus2. This region is added to the allowed locations policy automatically."
  type        = string
  default     = "eastus2"
}

variable "static_web_app_sku" {
  description = "Static Web App plan: Free ($0) or Standard (paid). Keep Free for this lab."
  type        = string
  default     = "Free"
}

variable "alerts_enabled" {
  description = "Create the security and service health alerts (an action group and activity log alerts on the subscription). They cover the whole subscription, so only one environment should own them (dev in this lab)."
  type        = bool
  default     = true
}

variable "alerts_owner_environment" {
  description = "For an environment with alerts_enabled = false: the environment that owns the alerts (for example \"dev\"). Its action group is looked up by name, so this environment's own alerts (the log volume alert) can email the same people. That environment must use the same workload, location and instance, and must be applied first. Empty means none."
  type        = string
  default     = ""

  validation {
    condition     = var.alerts_owner_environment == "" || !var.alerts_enabled
    error_message = "alerts_owner_environment is only for an environment that does not create its own alerts. With alerts_enabled = true, leave it empty."
  }

  validation {
    condition     = var.alerts_owner_environment != var.environment
    error_message = "alerts_owner_environment must name another environment, not this one."
  }
}

variable "defender_free_tier_enabled" {
  description = "Manage the Microsoft Defender for Cloud plans in code, each pinned to the Free tier, so a paid plan switched on by hand shows up as drift and is reverted by the next apply. The plans cover the whole subscription, so only one environment should own them (dev in this lab)."
  type        = bool
  default     = true
}

variable "resource_group_locks_enabled" {
  description = "Put a CanNotDelete lock on every resource group of this environment. Deletes and replacements inside the groups then fail until the lock is lifted (see docs/runbook.md). The pipeline identity needs the lock role from bootstrap/bootstrap.sh."
  type        = bool
  default     = false
}
