# ---------------------------------------------------------------------------
# Microsoft Defender for Cloud: enable paid plans (Defender CSPM off by default)
# ---------------------------------------------------------------------------
resource "azurerm_security_center_subscription_pricing" "vms" {
  tier          = "Standard"
  resource_type = "VirtualMachines"
}

resource "azurerm_security_center_subscription_pricing" "storage" {
  tier          = "Standard"
  resource_type = "StorageAccounts"
}

resource "azurerm_security_center_contact" "main" {
  email               = var.security_contact_email
  phone               = ""
  alert_notifications = true
  alerts_to_admins    = true
}

# Send Defender data to the central Log Analytics workspace
resource "azurerm_security_center_workspace" "main" {
  scope        = data.azurerm_subscription.current.id
  workspace_id = azurerm_log_analytics_workspace.main.id
}

# ---------------------------------------------------------------------------
# Azure Policy: built-in "Allowed locations" restricted to the deployment region
# ---------------------------------------------------------------------------
resource "azurerm_subscription_policy_assignment" "allowed_locations" {
  name                 = "allowed-locations"
  display_name         = "Allowed locations (${var.location})"
  subscription_id      = data.azurerm_subscription.current.id
  policy_definition_id = "/providers/Microsoft.Authorization/policyDefinitions/e56962a6-4747-49cd-b67b-bf8b01975c4c"

  parameters = jsonencode({
    listOfAllowedLocations = {
      value = [var.location]
    }
  })
}
