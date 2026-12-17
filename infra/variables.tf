variable "project" {
  type        = string
  description = "Short project name used in resource names (3-10 lowercase alphanumeric)."
  default     = "azops"

  validation {
    condition     = can(regex("^[a-z0-9]{3,10}$", var.project))
    error_message = "project must be 3-10 lowercase letters or digits."
  }
}

variable "environment" {
  type        = string
  description = "Environment name, e.g. dev, test, prod (max 4 chars)."
  default     = "dev"

  validation {
    condition     = length(var.environment) <= 4
    error_message = "environment must be 4 characters or fewer (storage account name limit)."
  }
}

variable "location" {
  type        = string
  description = "Azure region for all resources."
  default     = "eastus"
}

variable "tags" {
  type        = map(string)
  description = "Additional tags applied to every resource."
  default     = {}
}

variable "admin_username" {
  type        = string
  description = "Local administrator username for the VMs."
  default     = "azureadmin"
}

variable "ssh_public_key" {
  type        = string
  description = "SSH public key for the Linux VM (contents of id_ed25519.pub or id_rsa.pub)."
}

variable "windows_admin_password" {
  type        = string
  description = "Windows VM administrator password. Pass via TF_VAR_windows_admin_password, never commit."
  sensitive   = true
  default     = null
}

variable "deploy_windows_vm" {
  type        = bool
  description = "Whether to deploy the Windows Server VM."
  default     = true
}

variable "admin_public_ip" {
  type        = string
  description = "Your single public IPv4 address. Only this address may reach SSH/RDP and the storage account."

  validation {
    condition     = can(regex("^(\\d{1,3}\\.){3}\\d{1,3}$", var.admin_public_ip))
    error_message = "admin_public_ip must be a plain IPv4 address without CIDR suffix."
  }
}

variable "vm_size" {
  type        = string
  description = "VM SKU. Standard_B2s is inexpensive for labs."
  default     = "Standard_B2s"
}

variable "storage_replication_type" {
  type        = string
  description = "Storage account replication: LRS, ZRS, GRS, RAGRS."
  default     = "LRS"
}

variable "vault_storage_redundancy" {
  type        = string
  description = "Recovery Services Vault redundancy: LocallyRedundant, ZoneRedundant or GeoRedundant. Set before first backup."
  default     = "LocallyRedundant"
}

variable "backup_retention_days" {
  type        = number
  description = "Daily backup retention in days."
  default     = 14
}

variable "alert_email" {
  type        = string
  description = "Email receiving Azure Monitor alerts."
}

variable "security_contact_email" {
  type        = string
  description = "Email receiving Microsoft Defender for Cloud notifications."
}

variable "ops_group_object_id" {
  type        = string
  description = "Object ID of the Entra ID group created by scripts/entra/manage-entra-rbac.ps1."
}
