# ---------------------------------------------------------------------------
# Custom role: VM patch operator (least privilege for patching work)
# ---------------------------------------------------------------------------
resource "azurerm_role_definition" "vm_patch_operator" {
  name              = "${local.name_prefix} VM Patch Operator"
  scope             = azurerm_resource_group.main.id
  description       = "Start/restart VMs, assess and install patches. No access to data or networking."
  assignable_scopes = [azurerm_resource_group.main.id]

  permissions {
    actions = [
      "Microsoft.Resources/subscriptions/resourceGroups/read",
      "Microsoft.Compute/virtualMachines/read",
      "Microsoft.Compute/virtualMachines/start/action",
      "Microsoft.Compute/virtualMachines/restart/action",
      "Microsoft.Compute/virtualMachines/assessPatches/action",
      "Microsoft.Compute/virtualMachines/installPatches/action",
      "Microsoft.Compute/virtualMachines/extensions/read",
    ]
    not_actions = []
  }
}

# Ops group: read-only on the resource group
resource "azurerm_role_assignment" "ops_reader" {
  scope                = azurerm_resource_group.main.id
  role_definition_name = "Reader"
  principal_id         = var.ops_group_object_id
}

# Ops group: patch operations on the resource group
resource "azurerm_role_assignment" "ops_patch" {
  scope              = azurerm_resource_group.main.id
  role_definition_id = azurerm_role_definition.vm_patch_operator.role_definition_resource_id
  principal_id       = var.ops_group_object_id
}

# Ops group: manage backups in the vault
resource "azurerm_role_assignment" "ops_backup" {
  scope                = azurerm_recovery_services_vault.main.id
  role_definition_name = "Backup Contributor"
  principal_id         = var.ops_group_object_id
}

# Ops group: read blob data (data-plane role, separate from control-plane Reader)
resource "azurerm_role_assignment" "ops_blob_reader" {
  scope                = azurerm_storage_account.main.id
  role_definition_name = "Storage Blob Data Reader"
  principal_id         = var.ops_group_object_id
}
