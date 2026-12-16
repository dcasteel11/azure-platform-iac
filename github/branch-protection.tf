# -----------------------------------------------------------------------------
# Branch protection for main, as a repository ruleset
#
# main is the branch that deploys: deploy.yml applies from it, and the dev
# and production environments (main.tf) only accept jobs that run from it.
# So whoever can push to main can change Azure. This ruleset makes sure every
# change reaches main through a pull request whose CI checks passed:
#
#   pull request required   no direct pushes, not even by the repo owner
#   required status checks  the CI jobs in .github/workflows/ci.yml must pass
#   no force push           history on main cannot be rewritten
#   no deletion             main cannot be deleted
#
# Why a ruleset and not the older "branch protection rule": rulesets are the
# current GitHub feature, several can apply to one branch, they show who is
# allowed to bypass in one list (here: nobody), and they work on free
# personal repositories. See ADR 0023.
# -----------------------------------------------------------------------------

locals {
  # The CI job names in ci.yml, read from the workflow itself so a required
  # check can be compared with the jobs that really exist. A required check
  # that no job reports stays "Expected - Waiting" forever and blocks every
  # merge, so a typo or a renamed job must fail the plan, not the merge.
  # try() returns an empty list when the file is not there (for example when
  # this root is copied into another repo), and the precondition is skipped.
  ci_workflow_path = "${path.module}/../.github/workflows/ci.yml"
  ci_job_names = try(
    [for job in values(yamldecode(file(local.ci_workflow_path)).jobs) : job.name],
    []
  )
  unknown_required_checks = length(local.ci_job_names) == 0 ? [] : sort(setsubtract(var.required_status_checks, local.ci_job_names))
}

resource "github_repository_ruleset" "main" {
  name        = "protect-${var.deployment_branch}"
  repository  = var.repository
  target      = "branch"
  enforcement = var.ruleset_enforcement

  # Only main. The same variable drives the environments' branch rule, so the
  # branch that may deploy is always the branch that is protected.
  conditions {
    ref_name {
      include = ["refs/heads/${var.deployment_branch}"]
      exclude = []
    }
  }

  # No bypass_actors block: nobody, including repository admins, can skip
  # these rules. To get out of a jam, set ruleset_enforcement = "disabled"
  # and apply, which leaves a record in this root's history.

  rules {
    deletion         = true # block deleting main
    non_fast_forward = true # block force pushes

    # Merge commits stay allowed, so no required_linear_history: the
    # repository's history so far uses merge commits.

    pull_request {
      # 0 on a personal repo: GitHub never lets you approve your own pull
      # request, so 1 would block every merge. Raise it when a second person
      # reviews.
      required_approving_review_count = var.required_approvals

      # A new push after an approval needs a new approval.
      dismiss_stale_reviews_on_push = true

      # Every review comment thread must be resolved before merging.
      required_review_thread_resolution = true
    }

    required_status_checks {
      # false: a pull request does not have to be rebased onto the latest
      # main before merging. true is stricter but means updating every open
      # pull request after each merge.
      strict_required_status_checks_policy = var.strict_status_checks

      dynamic "required_check" {
        for_each = toset(var.required_status_checks)
        content {
          context = required_check.value

          # Only accept the result from GitHub Actions, so no other app (or
          # a commit status posted with a token) can fake a passing check.
          integration_id = var.status_check_integration_id
        }
      }
    }
  }

  lifecycle {
    precondition {
      condition     = length(local.unknown_required_checks) == 0
      error_message = "These required_status_checks are not job names in .github/workflows/ci.yml, so they would never report and every merge would be blocked: ${join(", ", local.unknown_required_checks)}"
    }
  }
}
