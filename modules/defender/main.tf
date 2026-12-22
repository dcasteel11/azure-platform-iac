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
  # Checkov wants every Defender plan on the paid Standard tier. Keeping them
  # on Free is the whole point of this module (ADR 0016), so these checks are
  # skipped here, on this one resource, with the reason. They still run on
  # everything else. See ADR 0027 for how skips are reviewed.
  #checkov:skip=CKV_AZURE_19:Free tier on purpose in this free-account lab (ADR 0016); Standard needs allow_paid_plans
  #checkov:skip=CKV_AZURE_55:Defender for Servers is a paid plan; Free on purpose (ADR 0016)
  #checkov:skip=CKV_AZURE_61:Defender for App Service is a paid plan; Free on purpose (ADR 0016)
  #checkov:skip=CKV_AZURE_69:Defender for Azure SQL is a paid plan; Free on purpose (ADR 0016)
  #checkov:skip=CKV_AZURE_79:Defender for SQL on machines is a paid plan; Free on purpose (ADR 0016)
  #checkov:skip=CKV_AZURE_84:Defender for Storage is a paid plan; Free on purpose (ADR 0016)
  #checkov:skip=CKV_AZURE_87:Defender for Key Vault is a paid plan; Free on purpose (ADR 0016)
  #checkov:skip=CKV_AZURE_234:Defender for Resource Manager is a paid plan; Free on purpose (ADR 0016)
  #checkov:skip=CKV_AZURE_271:Defender for Containers is a paid plan; no containers here (ADR 0016)
  #checkov:skip=CKV_AZURE_272:Defender for Cosmos DB is a paid plan; no Cosmos DB here (ADR 0016)
  #checkov:skip=CKV_AZURE_273:Defender for Databases is a paid plan; no databases here (ADR 0016)
  #checkov:skip=CKV_AZURE_274:Defender for open-source databases is a paid plan; none here (ADR 0016)
  #checkov:skip=CKV_AZURE_275:Agentless container scanning is a paid extension; no containers here (ADR 0016)
  #checkov:skip=CKV_AZURE_276:Agentless machine scanning is a paid extension; no VMs here (ADR 0016)
  #checkov:skip=CKV_AZURE_277:File Integrity Monitoring is a paid extension; no VMs here (ADR 0016)
  #checkov:skip=CKV_AZURE_278:Defender for DNS is a paid extension; Free on purpose (ADR 0016)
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
