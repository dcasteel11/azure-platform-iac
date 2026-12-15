# -----------------------------------------------------------------------------
# Version constraints for the GitHub settings root module.
#
# This is a separate Terraform root from the Azure platform in the repo root:
# it has its own provider (integrations/github), its own state and is run by
# hand, not by the pipeline. See README.md and ADR 0022.
#
# Terraform 1.7+ is needed for the mock_provider tests. CI uses 1.9.8.
# -----------------------------------------------------------------------------
terraform {
  required_version = ">= 1.7.0"

  required_providers {
    github = {
      source  = "integrations/github"
      version = "~> 6.0"
    }
  }
}
