# -----------------------------------------------------------------------------
# Microsoft Defender for Cloud plans, pinned to the free tier
#
# Defender for Cloud is on for every subscription at no cost: the free tier
# (Foundational CSPM) gives a secure score and security recommendations, for
# example "storage accounts should restrict network access". The paid plans
# add threat detection per resource type and are billed per resource, for
# example per server per month, and anyone with Contributor can switch one on
# with two clicks in the portal.
#
# This module writes the tier of each plan into code, set to "Free". That
# turns a paid plan switched on by hand into drift:
#
#   - the daily drift check (step 12) reports it in the "drift" issue
#   - the next approved apply sets it back to Free
#   - the step 14 alerts email Owners when any plan changes
#
# A "pricing" is not a resource you create. Every subscription already has one
# per plan, so Terraform only reads and updates the tier. Removing a plan from
# this module (or destroying it) sets that plan back to Free.
#
# Cost: $0. Free tier only, unless allow_paid_plans is set on purpose.
# -----------------------------------------------------------------------------

resource "azurerm_security_center_subscription_pricing" "this" {
  for_each = var.plans

  resource_type = each.key
  tier          = each.value

  lifecycle {
    # A plan set to Standard costs money per resource it protects, so the
    # caller has to say so twice: once in the plan map, once with
    # allow_paid_plans. A typo cannot start a bill.
    precondition {
      condition     = each.value == "Free" || var.allow_paid_plans
      error_message = "Defender plan ${each.key} is set to ${each.value}, which is billed per resource. Set allow_paid_plans = true to confirm, or set the plan back to Free."
    }
  }
}
