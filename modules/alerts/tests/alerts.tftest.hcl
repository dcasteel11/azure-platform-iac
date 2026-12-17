# -----------------------------------------------------------------------------
# Unit tests for the alerts module, run with: terraform test
#
# mock_provider replaces the real azurerm provider with a fake one, so these
# tests need no Azure account and create nothing. "command = plan" checks what
# Terraform would send to Azure, plus every validation and precondition.
# -----------------------------------------------------------------------------

mock_provider "azurerm" {}

variables {
  resource_group_name = "rg-plat-core-dev-eus-001"
  subscription_id     = "/subscriptions/00000000-0000-0000-0000-000000000000"
  action_group_name   = "ag-plat-dev-eus-001"
  name_suffix         = "plat-dev-eus-001"
}

run "defaults_alert_owners_on_security_changes" {
  command = plan

  assert {
    condition     = length(azurerm_monitor_activity_log_alert.administrative) == 9
    error_message = "Expected 9 administrative alerts: 2 role, 2 policy, 1 Key Vault, 2 NSG rule, 1 resource lock and 1 Defender plan operations."
  }

  assert {
    condition     = length(azurerm_monitor_activity_log_alert.service_health) == 1
    error_message = "A Service Health alert should be created by default."
  }

  assert {
    condition     = azurerm_monitor_activity_log_alert.administrative["role-assignment-write"].name == "alert-role-assignment-write-plat-dev-eus-001"
    error_message = "Alert names should be alert-<key>-<name_suffix>."
  }

  assert {
    condition     = one(azurerm_monitor_activity_log_alert.administrative["role-assignment-write"].criteria).operation_name == "Microsoft.Authorization/roleAssignments/write"
    error_message = "role-assignment-write should watch Microsoft.Authorization/roleAssignments/write."
  }

  assert {
    condition     = alltrue([for a in azurerm_monitor_activity_log_alert.administrative : length(one(a.criteria).statuses) == 1 && contains(one(a.criteria).statuses, "Succeeded")])
    error_message = "Administrative alerts should only fire on Succeeded, so each change sends one email."
  }

  assert {
    condition     = alltrue([for a in azurerm_monitor_activity_log_alert.administrative : a.scopes == toset(["/subscriptions/00000000-0000-0000-0000-000000000000"])])
    error_message = "Every alert should watch the whole subscription."
  }

  assert {
    condition     = alltrue([for a in azurerm_monitor_activity_log_alert.administrative : a.location == "global"])
    error_message = "Activity log alerts must be global."
  }

  assert {
    condition     = one(azurerm_monitor_activity_log_alert.service_health[0].criteria).category == "ServiceHealth"
    error_message = "The Service Health alert should use the ServiceHealth category."
  }

  assert {
    condition     = length(azurerm_monitor_action_group.this.arm_role_receiver) == 1 && one(azurerm_monitor_action_group.this.arm_role_receiver).role_id == "8e3af657-a8ff-443c-a75c-2fe8c4bcb635"
    error_message = "The action group should email subscription Owners (built-in Owner role ID) by default."
  }

  assert {
    condition     = length(azurerm_monitor_action_group.this.email_receiver) == 0
    error_message = "No email addresses should be added unless contact_emails is set."
  }

  assert {
    condition     = azurerm_monitor_action_group.this.short_name == "plat-alerts"
    error_message = "The default short name should be plat-alerts."
  }
}

run "extra_emails_become_email_receivers" {
  command = plan

  variables {
    contact_emails = ["ops@example.com", "oncall@example.com"]
  }

  assert {
    condition     = length(azurerm_monitor_action_group.this.email_receiver) == 2
    error_message = "Each contact email should become one email receiver."
  }
}

run "service_health_can_be_turned_off" {
  command = plan

  variables {
    service_health_events = []
  }

  assert {
    condition     = length(azurerm_monitor_activity_log_alert.service_health) == 0
    error_message = "An empty service_health_events list should create no Service Health alert."
  }
}

run "disabled_keeps_rules_but_turns_them_off" {
  command = plan

  variables {
    enabled = false
  }

  assert {
    condition     = alltrue([for a in azurerm_monitor_activity_log_alert.administrative : !a.enabled]) && !azurerm_monitor_activity_log_alert.service_health[0].enabled
    error_message = "enabled = false should keep every rule but switch it off."
  }
}

run "someone_must_receive_alerts" {
  command = plan

  variables {
    contact_roles  = []
    contact_emails = []
  }

  expect_failures = [azurerm_monitor_action_group.this]
}

run "short_name_longer_than_12_is_rejected" {
  command = plan

  variables {
    action_group_short_name = "platform-alerts"
  }

  expect_failures = [var.action_group_short_name]
}

run "unknown_role_is_rejected" {
  command = plan

  variables {
    contact_roles = ["Global Administrator"]
  }

  expect_failures = [var.contact_roles]
}

run "bad_operation_name_is_rejected" {
  command = plan

  variables {
    administrative_operations = {
      typo = {
        operation_name = "roleAssignments write"
        description    = "Not a valid operation name."
      }
    }
  }

  expect_failures = [var.administrative_operations]
}

run "unknown_service_health_event_is_rejected" {
  command = plan

  variables {
    service_health_events = ["Outage"]
  }

  expect_failures = [var.service_health_events]
}
