# -----------------------------------------------------------------------------
# GitHub environments for the deploy pipeline, as code
#
# A GitHub environment is a named deployment target with protection rules.
# A job that says "environment: production" waits until those rules pass.
# This file manages two, one per platform environment:
#
#   dev         deploys from main only; no approval by default
#   production  deploys from main only; a required reviewer must approve,
#               admins cannot skip the approval, optional wait timer
#
# Why the branch rule matters as much as the reviewer: the Azure login uses
# OIDC, and Entra ID trusts any token whose subject is
# "repo:<owner>/<repo>:environment:production". Without a branch rule, a
# workflow on any branch in this repo could name that environment, get the
# approval and log in with the apply identity. With the rule, GitHub refuses
# to start the job unless it runs from main. See ADR 0022.
# -----------------------------------------------------------------------------

locals {
  environments = {
    dev = {
      reviewers  = var.dev_reviewers
      wait_timer = 0
    }
    production = {
      reviewers  = var.production_reviewers
      wait_timer = var.production_wait_timer
    }
  }

  # Every username used anywhere, looked up once.
  all_reviewers = toset(concat(var.production_reviewers, var.dev_reviewers))
}

# Environments take numeric user IDs, not usernames, so look each one up.
# The lookup also fails the plan early if a username is misspelled.
data "github_user" "reviewer" {
  for_each = local.all_reviewers

  username = each.value
}

resource "github_repository_environment" "this" {
  for_each = local.environments

  repository  = var.repository
  environment = each.key

  # Minutes to wait after approval before the job starts.
  wait_timer = each.value.wait_timer

  # false: an admin (you) cannot skip the approval with "bypass". The rule
  # only means something if it applies to everyone.
  can_admins_bypass = false

  prevent_self_review = var.prevent_self_review

  # Only add the reviewers block when there is someone to add: an empty
  # block would still turn on "required reviewers" with nobody in it.
  dynamic "reviewers" {
    for_each = length(each.value.reviewers) > 0 ? [1] : []
    content {
      users = [for name in each.value.reviewers : tonumber(data.github_user.reviewer[name].id)]
    }
  }

  # custom_branch_policies = true means "only the branches listed in
  # github_repository_environment_deployment_policy below". The other
  # choice, protected_branches, would let any protected branch deploy, so a
  # ruleset added later for another branch would quietly widen who can
  # deploy. The ruleset in branch-protection.tf protects the same branch.
  deployment_branch_policy {
    protected_branches     = false
    custom_branch_policies = true
  }
}

# The branch allowed to deploy to each environment.
resource "github_repository_environment_deployment_policy" "branch" {
  for_each = github_repository_environment.this

  repository     = var.repository
  environment    = each.value.environment
  branch_pattern = var.deployment_branch
}
