# -----------------------------------------------------------------------------
# Unit tests for the static-web-app module, run with: terraform test
#
# mock_provider replaces azurerm with a fake, so nothing is created in Azure
# and no account is needed. "command = plan" checks the free-tier defaults and
# every validation rule.
# -----------------------------------------------------------------------------

mock_provider "azurerm" {}

variables {
  name                = "stapp-plat-dev-eus-001"
  resource_group_name = "rg-plat-app-dev-eus-001"
  tags = {
    environment   = "dev"
    owner         = "platform-team"
    "cost-center" = "lab"
  }
}

run "defaults_are_free_and_locked_down" {
  command = plan

  assert {
    condition     = azurerm_static_web_app.this.sku_tier == "Free" && azurerm_static_web_app.this.sku_size == "Free"
    error_message = "The default plan should be Free."
  }

  assert {
    condition     = azurerm_static_web_app.this.location == "eastus2"
    error_message = "The default region should be eastus2 (East US has no Static Web Apps)."
  }

  assert {
    condition     = azurerm_static_web_app.this.preview_environments_enabled == false
    error_message = "Preview environments should be off by default."
  }

  assert {
    condition     = azurerm_static_web_app.this.configuration_file_changes_enabled == true
    error_message = "staticwebapp.config.json must be allowed to set headers and routes."
  }

  assert {
    condition     = azurerm_static_web_app.this.tags["environment"] == "dev"
    error_message = "Tags should be passed through."
  }
}

run "standard_plan_can_be_chosen" {
  command = plan

  variables {
    sku      = "Standard"
    location = "westeurope"
  }

  assert {
    condition     = azurerm_static_web_app.this.sku_tier == "Standard" && azurerm_static_web_app.this.sku_size == "Standard"
    error_message = "sku should set both tier and size."
  }
}

run "rejects_region_without_static_web_apps" {
  command = plan

  variables {
    location = "eastus"
  }

  expect_failures = [var.location]
}

run "rejects_unknown_sku" {
  command = plan

  variables {
    sku = "Premium"
  }

  expect_failures = [var.sku]
}

run "rejects_bad_name" {
  command = plan

  variables {
    name = "-stapp-"
  }

  expect_failures = [var.name]
}

run "rejects_missing_required_tags" {
  command = plan

  variables {
    tags = { environment = "dev" }
  }

  expect_failures = [var.tags]
}
