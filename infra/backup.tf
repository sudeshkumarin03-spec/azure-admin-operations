# ---------------------------------------------------------------------------
# Recovery Services Vault (used by Azure Backup and Azure Site Recovery)
# ---------------------------------------------------------------------------
resource "azurerm_recovery_services_vault" "main" {
  name                = "rsv-${local.name_prefix}"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  sku                 = "Standard"
  soft_delete_enabled = true
  storage_mode_type   = var.vault_storage_redundancy
  tags                = local.tags
}

# ---------------------------------------------------------------------------
# Daily VM backup policy: 23:00 daily, daily retention + weekly Sunday copy
# ---------------------------------------------------------------------------
resource "azurerm_backup_policy_vm" "daily" {
  name                = "bkpol-${local.name_prefix}-daily"
  resource_group_name = azurerm_resource_group.main.name
  recovery_vault_name = azurerm_recovery_services_vault.main.name
  timezone            = "UTC"

  instant_restore_retention_days = 2

  backup {
    frequency = "Daily"
    time      = "23:00"
  }

  retention_daily {
    count = var.backup_retention_days
  }

  retention_weekly {
    count    = 4
    weekdays = ["Sunday"]
  }
}

resource "azurerm_backup_protected_vm" "linux" {
  resource_group_name = azurerm_resource_group.main.name
  recovery_vault_name = azurerm_recovery_services_vault.main.name
  source_vm_id        = azurerm_linux_virtual_machine.linux.id
  backup_policy_id    = azurerm_backup_policy_vm.daily.id
}

resource "azurerm_backup_protected_vm" "windows" {
  count               = var.deploy_windows_vm ? 1 : 0
  resource_group_name = azurerm_resource_group.main.name
  recovery_vault_name = azurerm_recovery_services_vault.main.name
  source_vm_id        = azurerm_windows_virtual_machine.windows[0].id
  backup_policy_id    = azurerm_backup_policy_vm.daily.id
}
