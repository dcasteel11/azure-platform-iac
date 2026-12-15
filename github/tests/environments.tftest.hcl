# -----------------------------------------------------------------------------
# Unit tests for the GitHub settings root, run with: terraform test
#
# mock_provider replaces the real GitHub provider, so these tests need no
# token and change nothing on GitHub. mock_data gives every looked-up user
# the same fixed numeric ID, which is enough to check that usernames are
# turned into IDs and land in the right environment.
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

run "defaults_dev_open_production_gated" {
  command = plan

  assert {
    condition     = join(",", sort(keys(github_repository_environment.this))) == "dev,production"
    error_message = "Expected exactly two environments: dev and production."
  }

  assert {
    condition     = length(github_repository_environment.this["dev"].reviewers) == 0
    error_message = "dev should have no required reviewers by default."
  }

  assert {
    condition     = length(github_repository_environment.this["production"].reviewers) == 1
    error_message = "production should have a reviewers block."
  }

  assert {
    condition     = contains(github_repository_environment.this["production"].reviewers[0].users, 1001)
    error_message = "The production reviewer should be passed as a numeric user ID."
  }

  assert {
    condition     = alltrue([for e in github_repository_environment.this : !e.can_admins_bypass])
    error_message = "Admins must not be able to bypass environment protection."
  }

  assert {
    condition     = alltrue([for e in github_repository_environment.this : e.deployment_branch_policy[0].custom_branch_policies && !e.deployment_branch_policy[0].protected_branches])
    error_message = "Every environment should use a custom branch policy."
  }

  assert {
    condition     = alltrue([for p in github_repository_environment_deployment_policy.branch : p.branch_pattern == "main"])
    error_message = "Only main should be allowed to deploy."
  }

  assert {
    condition     = length(github_repository_environment_deployment_policy.branch) == 2
    error_message = "Each environment needs its own branch policy."
  }

  assert {
    condition     = github_repository_environment.this["production"].wait_timer == 0 && !github_repository_environment.this["production"].prevent_self_review
    error_message = "Defaults should be no wait timer and self review allowed (a personal repo has one reviewer)."
  }

  assert {
    condition     = length(output.required_reviewer_ids["dev"]) == 0 && output.required_reviewer_ids["production"] == [1001]
    error_message = "required_reviewer_ids should show no dev reviewers and the one production reviewer."
  }
}

run "dev_reviewers_and_wait_timer" {
  command = plan

  variables {
    dev_reviewers         = ["dev-lead"]
    production_wait_timer = 10
    deployment_branch     = "release"
  }

  assert {
    condition     = length(github_repository_environment.this["dev"].reviewers) == 1 && contains(github_repository_environment.this["dev"].reviewers[0].users, 1001)
    error_message = "dev_reviewers should become dev's required reviewers."
  }

  assert {
    condition     = length(data.github_user.reviewer) == 2
    error_message = "Each username should be looked up once: octo-user and dev-lead."
  }

  assert {
    condition     = github_repository_environment.this["production"].wait_timer == 10 && github_repository_environment.this["dev"].wait_timer == 0
    error_message = "The wait timer should only apply to production."
  }

  assert {
    condition     = alltrue([for p in github_repository_environment_deployment_policy.branch : p.branch_pattern == "release"])
    error_message = "deployment_branch should be used for every environment."
  }
}

run "production_without_reviewer_is_rejected" {
  command = plan

  variables {
    production_reviewers = []
  }

  expect_failures = [var.production_reviewers]
}

run "too_many_reviewers_are_rejected" {
  command = plan

  variables {
    production_reviewers = ["a", "b", "c", "d", "e", "f", "g"]
  }

  expect_failures = [var.production_reviewers]
}

run "negative_wait_timer_is_rejected" {
  command = plan

  variables {
    production_wait_timer = -1
  }

  expect_failures = [var.production_wait_timer]
}

run "invalid_owner_is_rejected" {
  command = plan

  variables {
    github_owner = "not a name"
  }

  expect_failures = [var.github_owner]
}
