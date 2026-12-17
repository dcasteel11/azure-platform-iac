# -----------------------------------------------------------------------------
# Unit tests for the defender module, run with: terraform test
#
# mock_provider replaces the real azurerm provider with a fake one, so these
# tests need no Azure account and change nothing. "command = plan" checks what
# Terraform would send to Azure, plus every validation and precondition.
# -----------------------------------------------------------------------------

mock_provider "azurerm" {}

run "defaults_pin_every_plan_to_free" {
  command = plan

  assert {
    condition     = length(azurerm_security_center_subscription_pricing.this) == 11
    error_message = "Expected 11 managed Defender plans by default."
  }

  assert {
    condition     = alltrue([for p in azurerm_security_center_subscription_pricing.this : p.tier == "Free"])
    error_message = "Every default plan should be on the Free tier."
  }

  assert {
    condition     = azurerm_security_center_subscription_pricing.this["VirtualMachines"].resource_type == "VirtualMachines"
    error_message = "The map key should be passed to Azure as the plan's resource_type."
  }

  assert {
    condition     = azurerm_security_center_subscription_pricing.this["CloudPosture"].tier == "Free"
    error_message = "CloudPosture Free (Foundational CSPM, the secure score) should be managed."
  }

  assert {
    condition     = length(output.paid_plans) == 0
    error_message = "No plan should be paid by default."
  }
}

run "paid_plan_is_blocked_without_confirmation" {
  command = plan

  variables {
    plans = {
      VirtualMachines = "Standard"
    }
  }

  expect_failures = [
    azurerm_security_center_subscription_pricing.this,
  ]
}

run "paid_plan_is_allowed_when_confirmed" {
  command = plan

  variables {
    plans = {
      VirtualMachines = "Standard"
      StorageAccounts = "Free"
    }
    allow_paid_plans = true
  }

  assert {
    condition     = azurerm_security_center_subscription_pricing.this["VirtualMachines"].tier == "Standard"
    error_message = "A confirmed paid plan should be planned as Standard."
  }

  assert {
    # Compared as a string: a list never equals a tuple literal in Terraform.
    condition     = join(",", output.paid_plans) == "VirtualMachines"
    error_message = "paid_plans should list only the Standard plans."
  }
}

run "unknown_tier_is_rejected" {
  command = plan

  variables {
    plans = {
      VirtualMachines = "Premium"
    }
  }

  expect_failures = [
    var.plans,
  ]
}

run "deprecated_plan_is_rejected" {
  command = plan

  variables {
    plans = {
      KubernetesService = "Free"
    }
  }

  expect_failures = [
    var.plans,
  ]
}
