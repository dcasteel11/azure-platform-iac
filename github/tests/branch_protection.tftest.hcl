# -----------------------------------------------------------------------------
# Unit tests for the main branch ruleset, run with: terraform test
#
# Same mock provider as environments.tftest.hcl: no token, nothing changes on
# GitHub. The precondition test reads the real .github/workflows/ci.yml, so
# renaming a CI job without updating required_status_checks fails here, in
# CI, before it can block merges.
# -----------------------------------------------------------------------------

mock_provider "github" {
  mock_data "github_user" {
    defaults = {
      id = "1001"
    }
  }
}

variables {
  github_owner         = "octo-user"
  production_reviewers = ["octo-user"]
}

run "defaults_protect_main" {
  command = plan

  assert {
    condition     = github_repository_ruleset.main.target == "branch" && github_repository_ruleset.main.enforcement == "active"
    error_message = "The ruleset should target branches and be active by default."
  }

  assert {
    condition     = one(github_repository_ruleset.main.conditions[0].ref_name[0].include) == "refs/heads/main"
    error_message = "The ruleset should protect main only."
  }

  assert {
    condition     = length(github_repository_ruleset.main.bypass_actors) == 0
    error_message = "Nobody should be able to bypass the ruleset."
  }

  assert {
    condition     = github_repository_ruleset.main.rules[0].deletion && github_repository_ruleset.main.rules[0].non_fast_forward
    error_message = "Deleting main and force pushing to it should be blocked."
  }

  assert {
    condition     = github_repository_ruleset.main.rules[0].pull_request[0].required_approving_review_count == 0
    error_message = "A personal repo should need 0 approvals (you cannot approve your own pull request)."
  }

  assert {
    condition     = github_repository_ruleset.main.rules[0].pull_request[0].dismiss_stale_reviews_on_push && github_repository_ruleset.main.rules[0].pull_request[0].required_review_thread_resolution
    error_message = "New pushes should dismiss approvals and review threads must be resolved."
  }

  assert {
    condition     = length(github_repository_ruleset.main.rules[0].required_status_checks[0].required_check) == 6
    error_message = "All six CI jobs should be required checks."
  }

  assert {
    condition     = alltrue([for c in github_repository_ruleset.main.rules[0].required_status_checks[0].required_check : c.integration_id == 15368])
    error_message = "Every required check should only be accepted from GitHub Actions (app 15368)."
  }

  assert {
    condition     = !github_repository_ruleset.main.rules[0].required_status_checks[0].strict_required_status_checks_policy
    error_message = "Branches should not have to be up to date before merging by default."
  }

  assert {
    condition     = contains(output.required_status_checks, "fmt and validate")
    error_message = "The output should list the required checks."
  }
}

run "follows_deployment_branch_and_options" {
  command = plan

  variables {
    deployment_branch      = "release"
    required_approvals     = 2
    strict_status_checks   = true
    ruleset_enforcement    = "disabled"
    required_status_checks = ["tflint"]
  }

  assert {
    condition     = one(github_repository_ruleset.main.conditions[0].ref_name[0].include) == "refs/heads/release" && github_repository_ruleset.main.name == "protect-release"
    error_message = "The ruleset should follow deployment_branch, the same branch the environments allow."
  }

  assert {
    condition     = github_repository_ruleset.main.rules[0].pull_request[0].required_approving_review_count == 2
    error_message = "required_approvals should set the approval count."
  }

  assert {
    condition     = github_repository_ruleset.main.rules[0].required_status_checks[0].strict_required_status_checks_policy && github_repository_ruleset.main.enforcement == "disabled"
    error_message = "strict_status_checks and ruleset_enforcement should be passed through."
  }

  assert {
    condition     = length(github_repository_ruleset.main.rules[0].required_status_checks[0].required_check) == 1
    error_message = "Only the listed check should be required."
  }
}

run "unknown_check_name_is_rejected" {
  command = plan

  variables {
    required_status_checks = ["fmt and validate", "terraform-validate"]
  }

  expect_failures = [github_repository_ruleset.main]
}

run "empty_check_list_is_rejected" {
  command = plan

  variables {
    required_status_checks = []
  }

  expect_failures = [var.required_status_checks]
}

run "evaluate_mode_is_rejected" {
  command = plan

  variables {
    ruleset_enforcement = "evaluate"
  }

  expect_failures = [var.ruleset_enforcement]
}

run "too_many_approvals_are_rejected" {
  command = plan

  variables {
    required_approvals = 11
  }

  expect_failures = [var.required_approvals]
}
