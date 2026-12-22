output "action_group_id" {
  description = "Resource ID of the action group. Other alerts (for example a future log volume alert) can send to it."
  value       = azurerm_monitor_action_group.this.id
}

output "action_group_name" {
  description = "Name of the action group."
  value       = azurerm_monitor_action_group.this.name
}

output "alert_names" {
  description = "Names of all activity log alert rules this module created."
  value = concat(
    [for a in azurerm_monitor_activity_log_alert.administrative : a.name],
    azurerm_monitor_activity_log_alert.service_health[*].name,
  )
}
