output "resource_group_name" {
  value = azurerm_resource_group.main.name
}

output "linux_vm_name" {
  value = azurerm_linux_virtual_machine.linux.name
}

output "linux_public_ip" {
  value = azurerm_public_ip.linux.ip_address
}

output "windows_vm_name" {
  value = var.deploy_windows_vm ? azurerm_windows_virtual_machine.windows[0].name : null
}

output "windows_public_ip" {
  value = var.deploy_windows_vm ? azurerm_public_ip.windows[0].ip_address : null
}

output "vnet_name" {
  value = azurerm_virtual_network.main.name
}

output "nsg_name" {
  value = azurerm_network_security_group.app.name
}

output "storage_account_name" {
  value = azurerm_storage_account.main.name
}

output "recovery_vault_name" {
  value = azurerm_recovery_services_vault.main.name
}

output "log_analytics_workspace_id" {
  value = azurerm_log_analytics_workspace.main.id
}
