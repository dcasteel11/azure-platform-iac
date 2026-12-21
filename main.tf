# -----------------------------------------------------------------------------
# Root module
#
# This is the entry point that composes the platform. Each roadmap step adds a
# module under modules/ and wires it in here. See ROADMAP.md for the order.
# -----------------------------------------------------------------------------

# Globally unique names (Key Vault, storage accounts) need a suffix so they
# do not clash with anyone else's in Azure. Unless unique_suffix is set, use
# the first 4 characters of a SHA-256 hash of the subscription ID: stable for
# this subscription, different for every other one, and the ID itself is not
# revealed. The bootstrap script uses the same rule for the state account.
locals {
  unique_suffix = var.unique_suffix != "" ? var.unique_suffix : substr(sha256(data.azurerm_subscription.current.subscription_id), 0, 4)
}

# Step 2: naming and tagging.
# Every resource added in later steps takes its name from module.naming.names
# and its tags from module.naming.tags, for example:
#
#   resource "azurerm_resource_group" "platform" {
#     name     = module.naming.names.resource_group
#     location = var.location
#     tags     = module.naming.tags
#   }
module "naming" {
  source = "./modules/naming"

  workload      = var.workload
  environment   = var.environment
  location      = var.location
  instance      = var.instance
  unique_suffix = local.unique_suffix
  owner         = var.owner
  cost_center   = var.cost_center
  extra_tags    = var.extra_tags

  resource_group_purposes = var.resource_group_purposes
}

# Step 6: resource groups per environment.
# The same code runs for every environment; only the tfvars file changes:
#   terraform plan -var-file=environments/dev.tfvars
# Each environment also has its own state file (see environments/README.md).
module "resource_groups" {
  source = "./modules/resource-groups"

  names    = module.naming.resource_group_names
  location = var.location
  tags     = module.naming.tags
}

# Step 5: budget and cost alert.
# The subscription ID is read at plan time from the logged-in identity, so it
# never appears in code. Budgets are free; see modules/budget/README.md.
data "azurerm_subscription" "current" {}

module "budget" {
  source = "./modules/budget"
  count  = var.budget_enabled ? 1 : 0

  name            = module.naming.names.budget
  subscription_id = data.azurerm_subscription.current.id
  amount          = var.budget_amount
  contact_emails  = var.budget_contact_emails
}

# Step 7: Log Analytics workspace and diagnostic settings.
# One workspace per environment, in the core resource group, capped at a daily
# ingestion quota that keeps the month inside the free 5 GB. Later modules send
# their diagnostics to module.log_analytics.id.
module "log_analytics" {
  source = "./modules/log-analytics"

  name                = module.naming.names.log_analytics_workspace
  location            = var.location
  resource_group_name = module.resource_groups.names["core"]
  tags                = module.naming.tags

  retention_in_days = var.log_analytics_retention_days
  daily_quota_gb    = var.log_analytics_daily_quota_gb

  # The activity log setting covers the whole subscription, so only the
  # environment with activity_log_enabled = true creates it (dev, see tfvars).
  activity_log_enabled = var.activity_log_enabled
  subscription_id      = data.azurerm_subscription.current.id

  # Step 24 (extension): email the step 14 action group before the daily cap
  # is hit and logs are dropped. Costs about $0.50 a month per environment, so
  # it has its own switch (see tfvars). Step 25 turned it on in prod too, using
  # dev's action group (see local.alerts_action_group_id below). ADR 0025, 0026.
  volume_alert = var.log_volume_alert_enabled && local.alerts_action_group_found ? {
    action_group_id = local.alerts_action_group_id
    percent         = var.log_volume_alert_percent
  } : null
}

# Step 25 (extension): one action group, shared by every environment.
# The action group belongs to the environment that owns the alerts (dev, step
# 14). prod does not create a second one, which would mean a second set of
# subscription-wide alerts and every email twice. Instead prod finds dev's
# action group with a data source, which only reads: it never creates,
# changes or deletes anything, and dev's state stays the only owner.
#
# The name comes from the same naming module, called with dev's environment
# name, so it cannot drift from what dev created. No resource ID (which holds
# the subscription ID) is ever written in a tfvars file. See ADR 0026.
module "alerts_owner_naming" {
  source = "./modules/naming"
  count  = var.alerts_owner_environment != "" ? 1 : 0

  workload      = var.workload
  environment   = var.alerts_owner_environment
  location      = var.location
  instance      = var.instance
  unique_suffix = local.unique_suffix
  owner         = var.owner
  cost_center   = var.cost_center

  resource_group_purposes = ["core"]
}

# azurerm_resources searches the subscription and returns a list, which is
# empty when nothing matches. The more obvious azurerm_monitor_action_group
# data source fails the whole plan instead when the action group does not
# exist yet (prod planned before dev's first apply). The search is by name and
# type; the resource group is matched in the locals below.
data "azurerm_resources" "alerts_owner_action_group" {
  count = var.alerts_owner_environment != "" ? 1 : 0

  type = "Microsoft.Insights/actionGroups"
  name = module.alerts_owner_naming[0].names.action_group
}

locals {
  # IDs of the owner environment's action group: one item when it exists,
  # none before dev's first apply. Azure is not consistent about upper and
  # lower case in IDs, so compare in lower case.
  alerts_owner_action_group_ids = var.alerts_owner_environment == "" ? [] : [
    for match in data.azurerm_resources.alerts_owner_action_group[0].resources : match.id
    if strcontains(lower(match.id), lower("/resourceGroups/${module.alerts_owner_naming[0].resource_group_names["core"]}/"))
  ]

  # Known at plan time in both environments, so it can decide whether the
  # alert is created. (The action group ID itself is not known in dev until
  # dev's own action group has been created.)
  alerts_action_group_found = var.alerts_enabled || length(local.alerts_owner_action_group_ids) > 0

  # This environment's own action group if it creates one (dev), otherwise
  # the owner environment's (prod), otherwise null (no alert is created).
  alerts_action_group_id = (
    var.alerts_enabled ? module.alerts[0].action_group_id :
    length(local.alerts_owner_action_group_ids) > 0 ? local.alerts_owner_action_group_ids[0] :
    null
  )
}

# A check block reports a warning in the plan without failing it. When prod
# wants the alert but dev's action group is not there yet, the plan still
# works, leaves the alert out and says why. The next prod plan after dev's
# apply adds it (the daily drift check reports that as a planned change).
check "log_volume_alert_action_group" {
  assert {
    condition     = !var.log_volume_alert_enabled || local.alerts_action_group_found
    error_message = "log_volume_alert_enabled is true, but the action group of the \"${var.alerts_owner_environment}\" environment was not found, so the log volume alert is left out of this plan. Apply ${var.alerts_owner_environment} first (its alerts_enabled must be true), then plan again."
  }
}

# Step 8: hub-and-spoke networking.
# The hub VNet lives in the core resource group (shared services such as the
# Key Vault private endpoint in step 9); each spoke lives in the resource group
# with the same purpose, so the "app" spoke goes in the app group. Address
# ranges come from the tfvars file; names follow the resource group pattern:
#   vnet-<workload>-<role>-<environment>-<region>-<instance>
#   example: vnet-plat-hub-dev-eus-001
# VNets, subnets and NSGs are free. See modules/network/README.md and ADR 0009.
locals {
  vnet_names = {
    for role in concat(["hub"], keys(var.spoke_networks)) :
    role => join("-", ["vnet", var.workload, role, var.environment, module.naming.location_short, var.instance])
  }
}

module "network" {
  source = "./modules/network"

  location = var.location
  tags     = module.naming.tags

  hub = merge(var.hub_network, {
    name                = local.vnet_names["hub"]
    resource_group_name = module.resource_groups.names["core"]
  })

  # Each spoke key must also be in resource_group_purposes, because the spoke
  # is placed in the resource group with the same name.
  spokes = {
    for role, spoke in var.spoke_networks : role => merge(spoke, {
      name                = local.vnet_names[role]
      resource_group_name = module.resource_groups.names[role]
    })
  }

  # NSG logs go to this environment's workspace (step 7).
  diagnostics_enabled        = var.network_diagnostics_enabled
  log_analytics_workspace_id = module.log_analytics.id
}

# Step 9: Key Vault with RBAC authorization.
# One vault per environment in the core resource group, for example
# kv-plat-dev-eus1a2b. Access is decided by Azure role assignments (no access
# policies), the firewall denies every network not listed, and the audit log
# goes to the environment's workspace. The private endpoint is optional because
# it costs about $8 a month. See modules/key-vault/README.md and ADR 0010.
data "azurerm_client_config" "current" {}

module "key_vault" {
  source = "./modules/key-vault"

  name                = module.naming.names.key_vault
  location            = var.location
  resource_group_name = module.resource_groups.names["core"]
  tenant_id           = data.azurerm_client_config.current.tenant_id
  tags                = module.naming.tags

  soft_delete_retention_days = var.key_vault_soft_delete_retention_days
  purge_protection_enabled   = var.key_vault_purge_protection_enabled
  allowed_ip_rules           = var.key_vault_allowed_ip_rules
  role_assignments           = var.key_vault_role_assignments

  # When enabled, the private endpoint takes an IP from the hub's shared
  # subnet and the private DNS zone is linked to the hub and every spoke.
  private_endpoint = var.key_vault_private_endpoint_enabled ? {
    subnet_id           = module.network.subnet_ids[var.key_vault_private_endpoint_subnet]
    virtual_network_ids = merge({ hub = module.network.hub_vnet_id }, module.network.spoke_vnet_ids)
  } : null

  diagnostics_enabled        = true
  log_analytics_workspace_id = module.log_analytics.id
}

# Step 10: Azure Policy guardrails.
# Built-in policies assigned to the whole subscription: resources and resource
# groups only in allowed regions, no public IPs on network interfaces, and the
# naming module's required tags. Tag policies start in audit mode
# (require_tags_enforced = false): they list untagged resources without
# blocking anything, because Azure itself creates some untagged resources (for
# example NetworkWatcherRG). Like the budget, the assignments cover the whole
# subscription, so only one environment owns them (dev, see tfvars).
# Assignments are free. See modules/policy/README.md and ADR 0011.
module "policy" {
  source = "./modules/policy"
  count  = var.policy_enabled ? 1 : 0

  subscription_id = data.azurerm_subscription.current.id
  name_prefix     = var.workload

  # Default: only the platform's own region, plus the Static Web App's region
  # when the workload is on (Static Web Apps are not offered in every region).
  allowed_locations = distinct(concat(
    length(var.policy_allowed_locations) > 0 ? var.policy_allowed_locations : [var.location],
    var.static_web_app_enabled ? [var.static_web_app_location] : [],
  ))

  # The same list the naming module puts on every resource, so policy and
  # tagging can never disagree.
  required_tag_keys     = module.naming.required_tag_keys
  require_tags_enforced = var.policy_require_tags_enforced

  deny_nic_public_ip_enabled = true
}

# Step 11: free-tier workload.
# An Azure Static Web App on the Free plan, in the app resource group. Terraform
# creates the empty app; the deploy pipeline's "site" job then uploads the
# files in app/ with the app's deployment token. Static Web Apps only exist in
# a few regions (not eastus), so the app has its own location, which the
# allowed locations policy above also allows. depends_on makes sure that policy
# change is applied before the app is created, or Azure would deny it.
# The Free plan costs nothing. See modules/static-web-app/README.md and ADR 0012.
module "static_web_app" {
  source = "./modules/static-web-app"
  count  = var.static_web_app_enabled ? 1 : 0

  name                = module.naming.names.static_web_app
  resource_group_name = module.resource_groups.names["app"]
  location            = var.static_web_app_location
  sku                 = var.static_web_app_sku
  tags                = module.naming.tags

  depends_on = [module.policy]
}

# Step 14 (first extension after the roadmap): security and service health
# alerts. Emails subscription Owners within minutes when a role is granted or
# removed, a policy assignment is deleted or exempted, a Key Vault is deleted,
# an NSG rule changes, or Azure reports an outage or security advisory. The
# alerts watch the whole subscription, so, like the budget and policy, only
# one environment owns them (dev, see tfvars). Extra recipients reuse the
# budget's optional addresses (the BUDGET_ALERT_EMAILS secret).
# Activity log alerts are free, and the first 1,000 emails a month are free.
# See modules/alerts/README.md and ADR 0015.
module "alerts" {
  source = "./modules/alerts"
  count  = var.alerts_enabled ? 1 : 0

  resource_group_name = module.resource_groups.names["core"]
  subscription_id     = data.azurerm_subscription.current.id
  action_group_name   = module.naming.names.action_group
  name_suffix         = join("-", [var.workload, var.environment, module.naming.location_short, var.instance])
  contact_emails      = var.budget_contact_emails
  tags                = module.naming.tags
}

# Step 15 (extension): Microsoft Defender for Cloud, free tier.
# Every Defender plan is written in code with tier "Free". The free tier
# (Foundational CSPM) gives a secure score and security recommendations at no
# cost. A paid plan switched on in the portal is billed per resource, so here
# it becomes drift: the daily drift check reports it, the next approved apply
# sets it back to Free, and the step 14 alerts email Owners when any plan
# changes. Plans are set per subscription, so only dev owns them (see tfvars).
# See modules/defender/README.md and ADR 0016.
module "defender" {
  source = "./modules/defender"
  count  = var.defender_free_tier_enabled ? 1 : 0
}

# Step 23 (extension): delete locks on resource groups.
# A CanNotDelete lock on each of this environment's resource groups, so nobody
# can delete the group or anything in it (portal, CLI or a leaked Contributor
# token) without first removing the lock, which Contributor cannot do. prod
# turns it on (see tfvars); dev stays unlocked so the lab is easy to rebuild.
#
# depends_on lists every module that puts resources in these groups. That
# makes Terraform create the locks last, after everything else in an apply,
# and remove them first in a destroy, so "terraform destroy" works in one
# step. The pipeline needs an extra role for this (Microsoft.Authorization/
# locks/*), which bootstrap/bootstrap.sh adds as a small custom role.
# Locks are free. See modules/resource-locks/README.md and ADR 0024.
module "resource_locks" {
  source = "./modules/resource-locks"
  count  = var.resource_group_locks_enabled ? 1 : 0

  scopes = module.resource_groups.ids

  depends_on = [
    module.log_analytics,
    module.network,
    module.key_vault,
    module.static_web_app,
    module.alerts,
  ]
}
