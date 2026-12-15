output "environments" {
  description = "Environment names managed here. deploy.yml uses dev for the dev apply and production for the prod apply."
  value       = sort(keys(github_repository_environment.this))
}

output "required_reviewer_ids" {
  description = "Numeric GitHub user IDs that must approve, per environment. An empty list means no approval is needed."
  value = {
    for name, env in local.environments :
    name => [for user in sort(env.reviewers) : tonumber(data.github_user.reviewer[user].id)]
  }
}

output "deployment_branch" {
  description = "The only branch allowed to deploy to these environments."
  value       = var.deployment_branch
}
