# -----------------------------------------------------------------------------
# Inputs for the defender module
# -----------------------------------------------------------------------------

variable "plans" {
  description = <<-EOT
    Defender for Cloud plans to manage, as resource type => tier ("Free" or
    "Standard"). Plans not listed are left as they are in Azure. The default
    pins every current plan that has a free tier to Free. CloudPosture Free is
    Foundational CSPM, the secure score and recommendations.
  EOT
  type        = map(string)
  default = {
    AppServices                   = "Free"
    Arm                           = "Free"
    CloudPosture                  = "Free"
    Containers                    = "Free"
    CosmosDbs                     = "Free"
    KeyVaults                     = "Free"
    OpenSourceRelationalDatabases = "Free"
    SqlServerVirtualMachines      = "Free"
    SqlServers                    = "Free"
    StorageAccounts               = "Free"
    VirtualMachines               = "Free"
  }

  validation {
    condition     = alltrue([for tier in values(var.plans) : contains(["Free", "Standard"], tier)])
    error_message = "Each plan's tier must be Free or Standard."
  }

  # The deprecated plans (ContainerRegistry, KubernetesService, Dns) were
  # folded into Containers and Arm and can no longer be changed, so they are
  # rejected here with a clear message instead of failing at apply time.
  validation {
    condition = length(setsubtract(keys(var.plans), [
      "AI", "Api", "AppServices", "Arm", "CloudPosture", "Containers", "CosmosDbs", "KeyVaults",
      "OpenSourceRelationalDatabases", "SqlServerVirtualMachines", "SqlServers", "StorageAccounts", "VirtualMachines",
    ])) == 0
    error_message = "Unknown or deprecated Defender plan. Use AI, Api, AppServices, Arm, CloudPosture, Containers, CosmosDbs, KeyVaults, OpenSourceRelationalDatabases, SqlServerVirtualMachines, SqlServers, StorageAccounts or VirtualMachines."
  }
}

variable "allow_paid_plans" {
  description = "Must be true before any plan in var.plans can be Standard (paid). A guard against starting a bill by mistake."
  type        = bool
  default     = false
}
