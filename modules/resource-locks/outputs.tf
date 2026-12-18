output "ids" {
  description = "Lock IDs keyed like var.scopes, for example ids[\"core\"]."
  value       = { for key, lock in azurerm_management_lock.this : key => lock.id }
}

output "locked_scopes" {
  description = "Resource IDs that carry a lock, keyed like var.scopes."
  value       = { for key, lock in azurerm_management_lock.this : key => lock.scope }
}
