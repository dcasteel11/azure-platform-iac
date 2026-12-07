# -----------------------------------------------------------------------------
# Security and service health alerts
#
# The activity log (step 7) already records every create, change and delete in
# the subscription, but a log nobody reads protects nothing. This module turns
# the few entries that matter for security into email, within minutes:
#
#   - someone granted or removed an Azure role (who can do what changed)
#   - someone deleted a policy assignment or added a policy exemption
#     (a guardrail was switched off)
#   - someone deleted a Key Vault
#   - someone changed or deleted an NSG rule (who can reach what changed)
#   - someone changed a Defender for Cloud plan (a paid plan bills per
#     resource, see modules/defender)
#   - Azure reports an outage, a security advisory or an action you must take
#     (Service Health)
#
# Two building blocks:
#   Action group       WHO is told and HOW (email to subscription Owners and
#                      optional extra addresses). Reused by every alert.
#   Activity log alert WHAT triggers it: one operation in the activity log,
#                      watched across the whole subscription.
#
# Cost: activity log alerts are free, and an action group's first 1,000 emails
# a month are free. Nothing here needs a Log Analytics query, so nothing here
# adds ingestion either.
# -----------------------------------------------------------------------------

locals {
  # Built-in role GUIDs are the same in every tenant, so they are safe to
  # keep in code. Owner is the default receiver, the same people the budget
  # (step 5) emails.
  builtin_role_ids = {
    Owner                    = "8e3af657-a8ff-443c-a75c-2fe8c4bcb635"
    Contributor              = "b24988ac-6180-42a0-ab88-20f7382dd24c"
    "Monitoring Contributor" = "749f88d5-cbae-40b8-bcfc-e573ddc772fa"
    "Monitoring Reader"      = "43d0d8ad-25c7-4714-9337-8ba259a9fe05"
  }

  # Activity log alerts are always global, not tied to a region.
  alert_location = "global"
}

# WHO gets told. One action group for all the alerts in this module.
resource "azurerm_monitor_action_group" "this" {
  name                = var.action_group_name
  resource_group_name = var.resource_group_name
  location            = local.alert_location
  short_name          = var.action_group_short_name
  tags                = var.tags

  # Email everyone who holds these roles directly on the subscription. No
  # address is written in code, and the list follows role changes by itself.
  # Note: only users assigned the role directly on the subscription are
  # emailed, not members of a group that holds the role.
  dynamic "arm_role_receiver" {
    for_each = toset(var.contact_roles)

    content {
      name                    = "role-${lower(replace(arm_role_receiver.value, " ", "-"))}"
      role_id                 = local.builtin_role_ids[arm_role_receiver.value]
      use_common_alert_schema = true
    }
  }

  # Optional extra addresses. The list is sensitive, so loop over its
  # positions (not secret) and look each address up inside the block. The
  # addresses never show in plan output or CI logs.
  dynamic "email_receiver" {
    for_each = range(nonsensitive(length(var.contact_emails)))

    content {
      name                    = "email-${email_receiver.value + 1}"
      email_address           = var.contact_emails[email_receiver.value]
      use_common_alert_schema = true
    }
  }

  lifecycle {
    precondition {
      condition     = nonsensitive(length(var.contact_emails)) + length(var.contact_roles) > 0
      error_message = "Set at least one of contact_emails or contact_roles, or nobody gets the alerts."
    }
  }
}

# WHAT triggers an alert: one activity log operation each. An activity log
# alert matches a single operation name, so there is one alert per entry in
# var.administrative_operations, for example "role-assignment-write".
resource "azurerm_monitor_activity_log_alert" "administrative" {
  for_each = var.administrative_operations

  name                = "alert-${each.key}-${var.name_suffix}"
  resource_group_name = var.resource_group_name
  location            = local.alert_location
  scopes              = [var.subscription_id]
  description         = each.value.description
  enabled             = var.enabled
  tags                = var.tags

  criteria {
    category       = "Administrative"
    operation_name = each.value.operation_name

    # Every operation writes a "Started" and then a "Succeeded" or "Failed"
    # entry. Matching only "Succeeded" sends one email per real change.
    statuses = ["Succeeded"]
  }

  action {
    action_group_id = azurerm_monitor_action_group.this.id
  }
}

# Azure's own notices about this subscription: outages, security advisories
# and actions you must take (for example a retiring feature you use). Planned
# maintenance and informational notices are left out to keep email useful.
resource "azurerm_monitor_activity_log_alert" "service_health" {
  count = length(var.service_health_events) > 0 ? 1 : 0

  name                = "alert-service-health-${var.name_suffix}"
  resource_group_name = var.resource_group_name
  location            = local.alert_location
  scopes              = [var.subscription_id]
  description         = "Azure Service Health: ${join(", ", var.service_health_events)} affecting this subscription."
  enabled             = var.enabled
  tags                = var.tags

  criteria {
    category = "ServiceHealth"

    # No locations or services listed: any region and any service this
    # subscription uses. Azure already filters to what affects you.
    service_health {
      events = var.service_health_events
    }
  }

  action {
    action_group_id = azurerm_monitor_action_group.this.id
  }
}
