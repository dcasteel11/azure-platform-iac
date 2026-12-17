# -----------------------------------------------------------------------------
# Resource locks (delete locks)
#
# A management lock is a second safety catch that sits on top of RBAC. Even
# someone with Owner or Contributor cannot delete a locked resource group, or
# anything inside it, until the lock itself is removed. Removing a lock needs
# Microsoft.Authorization/locks/delete, which Contributor does not have, so a
# portal click, a stray "az group delete" or a leaked Contributor token cannot
# take prod down in one step.
#
# Two lock levels exist:
#   CanNotDelete  read and change are allowed, delete is blocked
#   ReadOnly      only reads are allowed. It also blocks some POST calls that
#                 look like reads (listing keys, the Static Web App deployment
#                 token), so it breaks deployments. This module does not
#                 allow it (see variables.tf).
#
# A lock on a resource group is inherited by every resource in it, including
# child resources such as NSG rules, diagnostic settings and role
# assignments. So with a lock in place, any Terraform change that deletes or
# replaces something in the group fails with "ScopeLocked". docs/runbook.md
# shows how to lift the lock for a planned change.
#
# Locks are free.
# -----------------------------------------------------------------------------

resource "azurerm_management_lock" "this" {
  # Keyed by purpose (core, app), like the resource groups, so adding a group
  # never renames the other locks. Keys come from the variable, which is known
  # at plan time even before the groups exist.
  for_each = var.scopes

  name       = var.name
  scope      = each.value
  lock_level = var.lock_level
  notes      = var.notes
}
