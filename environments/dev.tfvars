# -----------------------------------------------------------------------------
# dev environment
#
# Used by the deploy pipeline and locally with:
#   terraform plan -var-file=environments/dev.tfvars
# State key: platform.dev.tfstate
#
# Never put secrets, emails, subscription or tenant IDs in this file. It is
# committed to a public repo.
# -----------------------------------------------------------------------------

environment = "dev"
location    = "eastus"
instance    = "001"
owner       = "platform-team"
cost_center = "lab"

resource_group_purposes = ["core", "app"]

# One subscription hosts both environments in this lab, and a budget covers the
# whole subscription, so only one environment owns it. dev owns it because dev
# is deployed first.
budget_enabled = true
budget_amount  = 10

# The subscription activity log goes to dev's workspace for the same reason:
# one subscription, one diagnostic setting. See modules/log-analytics.
activity_log_enabled = true

# The free 5 GB of Log Analytics ingestion a month is shared by the whole
# billing account, not given per workspace. Now that the pipeline deploys
# prod too, the two daily caps together must stay under it:
# dev 0.10 + prod 0.05 = 0.15 GB a day, about 4.6 GB in a 31 day month.
# dev gets more because it also holds the subscription activity log.
log_analytics_daily_quota_gb = 0.1

# Email Owners when a day of billable logs passes 80% of that cap (step 24),
# before Azure starts dropping logs. The one alert rule in this repo that
# costs money: about $0.50 a month. Set to false to save it.
log_volume_alert_enabled = true

# Hub-and-spoke network (step 8). Ranges must not overlap prod, so dev uses
# 10.10.x.x (hub) and 10.11.x.x (spokes) and prod uses 10.20.x.x and 10.21.x.x.
# Each spoke key must also be in resource_group_purposes.
hub_network = {
  address_space = ["10.10.0.0/24"]
  subnets = {
    shared = { address_prefixes = ["10.10.0.0/26"] } # private endpoints for shared services
  }
}

spoke_networks = {
  app = {
    address_space = ["10.11.0.0/24"]
    subnets = {
      workload          = { address_prefixes = ["10.11.0.0/26"] }
      private-endpoints = { address_prefixes = ["10.11.0.64/26"] }
    }
  }
}

# Key Vault (step 9). dev keeps the shortest soft delete period and no purge
# protection, so the lab can be destroyed and rebuilt. The private endpoint
# (about $8 a month) is off; the vault firewall still denies by default.
key_vault_soft_delete_retention_days = 7
key_vault_purge_protection_enabled   = false
key_vault_private_endpoint_enabled   = false

# Azure Policy (step 10). Assignments cover the whole subscription, so, like
# the budget, only dev owns them. Tag policies start in audit mode: check
# Policy > Compliance in the portal, fix anything untagged, then set this to
# true so untagged resources are denied.
policy_enabled               = true
policy_require_tags_enforced = false

# Security and service health alerts (step 14). Activity log alerts watch the
# whole subscription, so dev owns them like the budget and policy.
alerts_enabled = true

# Defender for Cloud plans (step 15), pinned to the Free tier. Plans are set
# per subscription, so dev owns them like the alerts.
defender_free_tier_enabled = true

# Delete locks (step 23) stay off in dev, so the lab can be torn down and
# rebuilt freely and the dev apply does not need the lock role.
resource_group_locks_enabled = false

# Sample workload (step 11): a Static Web App on the Free plan. East US has no
# Static Web Apps, so it lives in eastus2; the policy above allows that region
# automatically while the app is enabled.
static_web_app_enabled  = true
static_web_app_location = "eastus2"
static_web_app_sku      = "Free"
