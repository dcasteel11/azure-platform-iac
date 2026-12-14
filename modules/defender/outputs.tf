# -----------------------------------------------------------------------------
# Outputs for the defender module
# -----------------------------------------------------------------------------

output "plan_tiers" {
  description = "Tier of every managed Defender plan, for example { VirtualMachines = \"Free\" }."
  value       = { for type, pricing in azurerm_security_center_subscription_pricing.this : type => pricing.tier }
}

output "paid_plans" {
  description = "Managed plans set to Standard (paid). Empty unless allow_paid_plans is true."
  value       = sort([for type, pricing in azurerm_security_center_subscription_pricing.this : type if pricing.tier != "Free"])
}
