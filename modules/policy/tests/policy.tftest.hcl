# -----------------------------------------------------------------------------
# Unit tests for the policy module, run with: terraform test
#
# mock_provider replaces the real azurerm provider with a fake one, so these
# tests need no Azure account and create nothing. "command = plan" checks what
# Terraform would send to Azure, plus every validation and precondition.
# -----------------------------------------------------------------------------

mock_provider "azurerm" {}

variables {
  subscription_id   = "/subscriptions/00000000-0000-0000-0000-000000000000"
  allowed_locations = ["eastus"]
  required_tag_keys = ["cost-center", "environment", "owner"]
}

run "defaults_assign_locations_nic_and_tags" {
  command = plan

  # 2 location policies + 1 NIC policy + 3 tags x (resources + resource groups)
  assert {
    condition     = length(azurerm_subscription_policy_assignment.this) == 9
    error_message = "Expected 9 assignments: 2 locations, 1 NIC public IP and 6 tag assignments."
  }

  assert {
    condition     = azurerm_subscription_policy_assignment.this["allowed-locations"].name == "plat-allowed-locations"
    error_message = "Assignment names should be <name_prefix>-<key>."
  }

  assert {
    condition     = jsondecode(azurerm_subscription_policy_assignment.this["allowed-locations"].parameters).listOfAllowedLocations.value == ["eastus"]
    error_message = "allowed_locations should be passed to the policy as listOfAllowedLocations."
  }

  assert {
    condition     = jsondecode(azurerm_subscription_policy_assignment.this["allowed-locations-rg"].parameters).effect.value == "Deny"
    error_message = "Location policies should deny by default."
  }

  assert {
    condition     = endswith(azurerm_subscription_policy_assignment.this["deny-nic-public-ip"].policy_definition_id, "83a86a26-fd1f-447c-b59d-e51f44264114")
    error_message = "The NIC assignment should use the built-in 'Network interfaces should not have public IPs' definition."
  }

  assert {
    condition     = azurerm_subscription_policy_assignment.this["deny-nic-public-ip"].enforce
    error_message = "The NIC public IP policy should be enforced."
  }

  assert {
    condition     = jsondecode(azurerm_subscription_policy_assignment.this["require-tag-owner"].parameters).tagName.value == "owner"
    error_message = "Each require-tag assignment should pass its tag as tagName."
  }

  assert {
    condition     = alltrue([for k, a in azurerm_subscription_policy_assignment.this : !a.enforce if startswith(k, "require-")])
    error_message = "Tag policies should start in audit mode (enforce = false)."
  }

  assert {
    condition     = length(output.enforced_assignment_names) == 3
    error_message = "Only the 2 location policies and the NIC policy should be enforced by default."
  }

  assert {
    condition     = alltrue([for a in azurerm_subscription_policy_assignment.this : length(a.non_compliance_message) == 1])
    error_message = "Every assignment should have a non-compliance message."
  }
}

run "tags_can_be_enforced" {
  command = plan

  variables {
    require_tags_enforced = true
  }

  assert {
    condition     = alltrue([for a in azurerm_subscription_policy_assignment.this : a.enforce])
    error_message = "With require_tags_enforced = true every assignment should be enforced."
  }
}

run "nic_policy_can_be_turned_off_and_no_tags" {
  command = plan

  variables {
    deny_nic_public_ip_enabled = false
    required_tag_keys          = []
  }

  assert {
    condition     = join(",", sort(keys(azurerm_subscription_policy_assignment.this))) == "allowed-locations,allowed-locations-rg"
    error_message = "Only the two location assignments should remain."
  }
}

run "audit_effect_and_several_locations" {
  command = plan

  variables {
    allowed_locations        = ["eastus", "eastus2"]
    allowed_locations_effect = "Audit"
    name_prefix              = "lab"
  }

  assert {
    condition     = jsondecode(azurerm_subscription_policy_assignment.this["allowed-locations"].parameters).effect.value == "Audit"
    error_message = "allowed_locations_effect should be passed to the policy."
  }

  assert {
    condition     = length(jsondecode(azurerm_subscription_policy_assignment.this["allowed-locations"].parameters).listOfAllowedLocations.value) == 2
    error_message = "Both regions should be allowed."
  }

  assert {
    condition     = azurerm_subscription_policy_assignment.this["allowed-locations"].name == "lab-allowed-locations"
    error_message = "name_prefix should be used in assignment names."
  }
}

run "empty_locations_are_rejected" {
  command = plan

  variables {
    allowed_locations = []
  }

  expect_failures = [var.allowed_locations]
}

run "display_name_location_is_rejected" {
  command = plan

  variables {
    allowed_locations = ["East US"]
  }

  expect_failures = [var.allowed_locations]
}

run "unknown_effect_is_rejected" {
  command = plan

  variables {
    allowed_locations_effect = "Block"
  }

  expect_failures = [var.allowed_locations_effect]
}

run "bad_subscription_id_is_rejected" {
  command = plan

  variables {
    subscription_id = "00000000-0000-0000-0000-000000000000"
  }

  expect_failures = [var.subscription_id]
}

run "bad_tag_key_is_rejected" {
  command = plan

  variables {
    required_tag_keys = ["Cost Center"]
  }

  expect_failures = [var.required_tag_keys]
}
