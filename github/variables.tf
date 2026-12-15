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
