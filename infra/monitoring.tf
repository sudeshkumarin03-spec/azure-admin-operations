# ---------------------------------------------------------------------------
# Log Analytics workspace (central store for Azure Monitor and Defender data)
# ---------------------------------------------------------------------------
resource "azurerm_log_analytics_workspace" "main" {
  name                = "log-${local.name_prefix}"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  sku                 = "PerGB2018"
  retention_in_days   = 30
  tags                = local.tags
}

# Vault diagnostics -> Log Analytics (backup job audit trail)
resource "azurerm_monitor_diagnostic_setting" "vault" {
  name                       = "diag-vault"
  target_resource_id         = azurerm_recovery_services_vault.main.id
  log_analytics_workspace_id = azurerm_log_analytics_workspace.main.id

  enabled_log {
    category_group = "allLogs"
  }
}

# VNet metrics -> Log Analytics
resource "azurerm_monitor_diagnostic_setting" "vnet" {
  name                       = "diag-vnet"
  target_resource_id         = azurerm_virtual_network.main.id
  log_analytics_workspace_id = azurerm_log_analytics_workspace.main.id

  metric {
    category = "AllMetrics"
  }
}

# ---------------------------------------------------------------------------
# Azure Monitor Agent (VM extensions)
# ---------------------------------------------------------------------------
resource "azurerm_virtual_machine_extension" "ama_linux" {
  name                       = "AzureMonitorLinuxAgent"
  virtual_machine_id         = azurerm_linux_virtual_machine.linux.id
  publisher                  = "Microsoft.Azure.Monitor"
  type                       = "AzureMonitorLinuxAgent"
  type_handler_version       = "1.0"
  auto_upgrade_minor_version = true
  automatic_upgrade_enabled  = true
}

resource "azurerm_virtual_machine_extension" "ama_windows" {
  count                      = var.deploy_windows_vm ? 1 : 0
  name                       = "AzureMonitorWindowsAgent"
  virtual_machine_id         = azurerm_windows_virtual_machine.windows[0].id
  publisher                  = "Microsoft.Azure.Monitor"
  type                       = "AzureMonitorWindowsAgent"
  type_handler_version       = "1.2"
  auto_upgrade_minor_version = true
  automatic_upgrade_enabled  = true
}

# ---------------------------------------------------------------------------
# Data Collection Rules: performance counters, syslog and Windows events
# ---------------------------------------------------------------------------
resource "azurerm_monitor_data_collection_rule" "linux" {
  name                = "dcr-${local.name_prefix}-lnx"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  kind                = "Linux"
  tags                = local.tags

  destinations {
    log_analytics {
      name                  = "law-destination"
      workspace_resource_id = azurerm_log_analytics_workspace.main.id
    }
  }

  data_flow {
    streams      = ["Microsoft-Perf", "Microsoft-Syslog"]
    destinations = ["law-destination"]
  }

  data_sources {
    performance_counter {
      name                          = "linux-perf"
      streams                       = ["Microsoft-Perf"]
      sampling_frequency_in_seconds = 60
      counter_specifiers = [
        "Processor(*)\\% Processor Time",
        "Memory(*)\\Available MBytes Memory",
        "Logical Disk(*)\\% Free Space",
      ]
    }

    syslog {
      name           = "linux-syslog"
      facility_names = ["auth", "authpriv", "daemon", "kern"]
      log_levels     = ["Warning", "Error", "Critical", "Alert", "Emergency"]
      streams        = ["Microsoft-Syslog"]
    }
  }
}

resource "azurerm_monitor_data_collection_rule" "windows" {
  count               = var.deploy_windows_vm ? 1 : 0
  name                = "dcr-${local.name_prefix}-win"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  kind                = "Windows"
  tags                = local.tags

  destinations {
    log_analytics {
      name                  = "law-destination"
      workspace_resource_id = azurerm_log_analytics_workspace.main.id
    }
  }

  data_flow {
    streams      = ["Microsoft-Perf", "Microsoft-Event"]
    destinations = ["law-destination"]
  }

  data_sources {
    performance_counter {
      name                          = "win-perf"
      streams                       = ["Microsoft-Perf"]
      sampling_frequency_in_seconds = 60
      counter_specifiers = [
        "\\Processor(_Total)\\% Processor Time",
        "\\Memory\\Available MBytes",
        "\\LogicalDisk(_Total)\\% Free Space",
      ]
    }

    windows_event_log {
      name           = "win-events"
      streams        = ["Microsoft-Event"]
      x_path_queries = ["System!*[System[(Level=1 or Level=2 or Level=3)]]"]
    }
  }
}

resource "azurerm_monitor_data_collection_rule_association" "linux" {
  name                    = "dcra-linux"
  target_resource_id      = azurerm_linux_virtual_machine.linux.id
  data_collection_rule_id = azurerm_monitor_data_collection_rule.linux.id
}

resource "azurerm_monitor_data_collection_rule_association" "windows" {
  count                   = var.deploy_windows_vm ? 1 : 0
  name                    = "dcra-windows"
  target_resource_id      = azurerm_windows_virtual_machine.windows[0].id
  data_collection_rule_id = azurerm_monitor_data_collection_rule.windows[0].id
}

# ---------------------------------------------------------------------------
# Alerting: action group + CPU metric alert
# ---------------------------------------------------------------------------
resource "azurerm_monitor_action_group" "ops" {
  name                = "ag-${local.name_prefix}-ops"
  resource_group_name = azurerm_resource_group.main.name
  short_name          = "opsalerts"
  tags                = local.tags

  email_receiver {
    name                    = "ops-email"
    email_address           = var.alert_email
    use_common_alert_schema = true
  }
}

resource "azurerm_monitor_metric_alert" "linux_cpu_high" {
  name                = "alert-${local.name_prefix}-lnx-cpu"
  resource_group_name = azurerm_resource_group.main.name
  scopes              = [azurerm_linux_virtual_machine.linux.id]
  description         = "Linux VM average CPU above 85% for 15 minutes."
  severity            = 2
  frequency           = "PT5M"
  window_size         = "PT15M"
  tags                = local.tags

  criteria {
    metric_namespace = "Microsoft.Compute/virtualMachines"
    metric_name      = "Percentage CPU"
    aggregation      = "Average"
    operator         = "GreaterThan"
    threshold        = 85
  }

  action {
    action_group_id = azurerm_monitor_action_group.ops.id
  }
}
