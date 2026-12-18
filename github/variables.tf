# -----------------------------------------------------------------------------
# Inputs for the GitHub settings root module. See README.md for the table.
#
# Usernames are public, but they are still passed in at run time (or from a
# local terraform.tfvars that is not committed) so the code works unchanged
# for anyone who forks the repo.
# -----------------------------------------------------------------------------

variable "github_owner" {
  description = "GitHub user or organization that owns the repository, for example \"octo-user\"."
  type        = string

  validation {
    condition     = can(regex("^[A-Za-z0-9](?:[A-Za-z0-9-]{0,38})$", var.github_owner))
    error_message = "github_owner must be a GitHub user or organization name: letters, digits and hyphens, at most 39 characters."
  }
}

variable "repository" {
  description = "Repository name, without the owner."
  type        = string
  default     = "azure-platform-iac"
}

variable "deployment_branch" {
  description = "The only branch whose workflow runs may deploy to these environments. Matches deploy.yml, which only applies on main."
  type        = string
  default     = "main"
}

variable "production_reviewers" {
  description = "GitHub usernames who may approve a prod apply (the 'production' environment). At least 1, at most 6 (a GitHub limit). On a personal repo this is usually just you."
  type        = list(string)

  validation {
    condition     = length(var.production_reviewers) >= 1 && length(var.production_reviewers) <= 6
    error_message = "production_reviewers needs 1 to 6 usernames. Without a reviewer, prod would apply with no approval."
  }
}

variable "dev_reviewers" {
  description = "GitHub usernames who must approve a dev apply. Empty (default) means dev applies right after merge to main, without waiting. At most 6."
  type        = list(string)
  default     = []

  validation {
    condition     = length(var.dev_reviewers) <= 6
    error_message = "dev_reviewers can have at most 6 usernames (a GitHub limit)."
  }
}

variable "production_wait_timer" {
  description = "Minutes a prod apply waits after approval before it starts (0 to 43200). A few minutes gives time to cancel a run approved by mistake."
  type        = number
  default     = 0

  validation {
    condition     = var.production_wait_timer >= 0 && var.production_wait_timer <= 43200 && floor(var.production_wait_timer) == var.production_wait_timer
    error_message = "production_wait_timer must be a whole number of minutes from 0 to 43200 (30 days)."
  }
}

variable "prevent_self_review" {
  description = "true stops the person who started a run from approving it. Leave false on a personal repo, or nobody can approve your own merges."
  type        = bool
  default     = false
}

# --- Branch protection (branch-protection.tf) --------------------------------

variable "required_status_checks" {
  description = "CI job names (the 'name:' of each job in .github/workflows/ci.yml) that must pass before a pull request can merge into main. The plan fails if a name is not a job in ci.yml."
  type        = list(string)
  default = [
    "fmt and validate",
    "tflint",
    "checkov",
    "docs links",
    "smoke test script",
    "workflow lint",
  ]

  validation {
    condition     = length(var.required_status_checks) >= 1
    error_message = "required_status_checks needs at least one check. Without one, broken code can merge into the branch that deploys."
  }
}

variable "required_approvals" {
  description = "Approving reviews a pull request needs before it can merge into main (0 to 10). Keep 0 on a personal repo: GitHub does not let you approve your own pull request."
  type        = number
  default     = 0

  validation {
    condition     = var.required_approvals >= 0 && var.required_approvals <= 10 && floor(var.required_approvals) == var.required_approvals
    error_message = "required_approvals must be a whole number from 0 to 10."
  }
}

variable "strict_status_checks" {
  description = "true requires a pull request to be up to date with main before it merges. Safer, but every open pull request must be updated after each merge."
  type        = bool
  default     = false
}

variable "ruleset_enforcement" {
  description = "\"active\" enforces the main branch ruleset, \"disabled\" keeps it but turns it off (the break-glass switch). \"evaluate\" (report only) needs GitHub Enterprise, so it is not allowed here."
  type        = string
  default     = "active"

  validation {
    condition     = contains(["active", "disabled"], var.ruleset_enforcement)
    error_message = "ruleset_enforcement must be \"active\" or \"disabled\"."
  }
}

variable "status_check_integration_id" {
  description = "GitHub App ID that must report the required checks. 15368 is GitHub Actions. Set to null to accept a check with that name from any source (not recommended)."
  type        = number
  default     = 15368
  nullable    = true
}
