# -----------------------------------------------------------------------------
# GitHub provider
#
# The token is read from the GITHUB_TOKEN environment variable, never from a
# file in this repo. The easiest way on your own computer is the GitHub CLI:
#
#   export GITHUB_TOKEN="$(gh auth token)"
#
# The token needs admin rights on the repository, because environments and
# their protection rules are repository settings. Your own account has that
# on your own repo. A fine-grained token needs "Administration: read and
# write" and "Environments: read and write" on this one repository.
# -----------------------------------------------------------------------------
provider "github" {
  owner = var.github_owner
}
