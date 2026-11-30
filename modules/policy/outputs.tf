output "assignment_ids" {
  description = "Policy assignment IDs keyed by short name, for example assignment_ids[\"allowed-locations\"]."
  value       = { for key, a in azurerm_subscription_policy_assignment.this : key => a.id }
}

output "assignment_names" {
  description = "Policy assignment names, for example [\"plat-allowed-locations\", ...]. Use them with az policy state list."
  value       = sort([for a in azurerm_subscription_policy_assignment.this : a.name])
}

output "enforced_assignment_names" {
  description = "Assignments that block non-compliant requests. The rest only report (DoNotEnforce)."
  value       = sort([for a in azurerm_subscription_policy_assignment.this : a.name if a.enforce])
}
