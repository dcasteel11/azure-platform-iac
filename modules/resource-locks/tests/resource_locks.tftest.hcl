# -----------------------------------------------------------------------------
# Unit tests for the resource-locks module, run with: terraform test
#
# mock_provider replaces azurerm with a fake, so nothing is created in Azure
# and no account is needed. "command = plan" checks the planned values and
# every validation rule. The subscription GUID below is all zeros on purpose.
# -----------------------------------------------------------------------------

mock_provider "azurerm" {}

variables {
  scopes = {
    core = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-plat-core-prod-eus-001"
    app  = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-plat-app-prod-eus-001"
  }
}

run "locks_every_scope_against_delete" {
  command = plan

  assert {
    condition     = length(azurerm_management_lock.this) == 2
    error_message = "Expected one lock per entry in scopes."
  }

  assert {
    condition     = azurerm_management_lock.this["core"].scope == var.scopes["core"]
    error_message = "The core lock should sit on the core resource group."
  }

  assert {
    condition     = alltrue([for l in azurerm_management_lock.this : l.lock_level == "CanNotDelete"])
    error_message = "Every lock should be CanNotDelete by default."
  }

  assert {
    condition     = alltrue([for l in azurerm_management_lock.this : l.name == "cannot-delete"])
    error_message = "Every lock should use the default name."
  }

  assert {
    condition     = alltrue([for l in azurerm_management_lock.this : strcontains(l.notes, "docs/runbook.md")])
    error_message = "The notes shown in the portal should point to the runbook."
  }
}

run "rejects_read_only" {
  command = plan

  variables {
    lock_level = "ReadOnly"
  }

  expect_failures = [var.lock_level]
}

run "rejects_subscription_scope" {
  command = plan

  variables {
    scopes = { sub = "/subscriptions/00000000-0000-0000-0000-000000000000" }
  }

  expect_failures = [var.scopes]
}

run "rejects_empty_scopes" {
  command = plan

  variables {
    scopes = {}
  }

  expect_failures = [var.scopes]
}

run "rejects_bad_lock_name" {
  command = plan

  variables {
    name = "no/slashes"
  }

  expect_failures = [var.name]
}
