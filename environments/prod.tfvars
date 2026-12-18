# -----------------------------------------------------------------------------
# prod environment
#
# Used locally with:
#   terraform plan -var-file=environments/prod.tfvars
# State key: platform.prod.tfstate (a separate state from dev)
#
# Never put secrets, emails, subscription or tenant IDs in this file. It is
# committed to a public repo.
# -----------------------------------------------------------------------------

environment = "prod"
location    = "eastus"
instance    = "001"
owner       = "platform-team"
cost_center = "lab"

resource_group_purposes = ["core", "app"]

extra_tags = {
  criticality = "high"
}

# The subscription budget is owned by dev (see dev.tfvars). Creating it here
# too would add a second budget on the same subscription and double the emails.
budget_enabled = false

# The subscription activity log is sent to dev's workspace (see dev.tfvars).
# prod still gets its own workspace for its own resources.
activity_log_enabled = false

# Shares the free 5 GB a month with dev's workspace (see dev.tfvars):
# 0.10 + 0.05 = 0.15 GB a day for both together.
log_analytics_daily_quota_gb = 0.05

# Off: the action group it emails is in dev's state (alerts_enabled = false
# below), and a second rule would cost another $0.50 a month. See ADR 0025.
log_volume_alert_enabled = false

# Hub-and-spoke network (step 8). Same shape as dev, different ranges, so the
# two environments could be peered later without overlapping.
hub_network = {
  address_space = ["10.20.0.0/24"]
  subnets = {
    shared = { address_prefixes = ["10.20.0.0/26"] }
  }
}

spoke_networks = {
  app = {
    address_space = ["10.21.0.0/24"]
    subnets = {
      workload          = { address_prefixes = ["10.21.0.0/26"] }
      private-endpoints = { address_prefixes = ["10.21.0.64/26"] }
    }
  }
}

# Key Vault (step 9). prod keeps deleted secrets for 30 days and turns on purge
# protection, so nobody (not even an Owner) can permanently delete the vault or
# a secret before that time. Purge protection can never be turned off again.
# For a real production platform, also set key_vault_private_endpoint_enabled.
key_vault_soft_delete_retention_days = 30
key_vault_purge_protection_enabled   = true
key_vault_private_endpoint_enabled   = false

# Azure Policy (step 10) is owned by dev (see dev.tfvars). The assignments are
# subscription-wide, so they already protect prod's resource groups.
policy_enabled = false

# Owned by dev (see dev.tfvars). A second set would send every email twice.
alerts_enabled = false

# Defender for Cloud plans are per subscription and owned by dev.
defender_free_tier_enabled = false

# Delete locks (step 23). Every prod resource group gets a CanNotDelete lock:
# nothing in prod can be deleted in the portal or by the CLI, even by an
# Owner, until the lock is removed. A planned change that deletes or replaces
# a prod resource needs the lock lifted first (docs/runbook.md, "Change
# something a lock protects"). Needs the lock role from bootstrap.sh.
resource_group_locks_enabled = true

# Sample workload (step 11). The region must be one dev's policy allows, which
# is the case while both use eastus2. The Free plan allows 10 apps per
# subscription, so dev and prod each having one is fine.
static_web_app_enabled  = true
static_web_app_location = "eastus2"
static_web_app_sku      = "Free"
