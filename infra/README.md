# Infrastructure (Terraform)

Deploys the workload landing zone: resource group, VNet and NSG, Linux and Windows VMs, storage account, Recovery Services Vault with backup, Log Analytics with Azure Monitor Agent and Data Collection Rules, Defender for Cloud plans, an Allowed-locations policy, and RBAC for the operations group.

## Files

| File | Purpose |
|---|---|
| `providers.tf` | Terraform and provider versions, azurerm backend (OIDC) |
| `variables.tf` | Inputs with validation rules |
| `main.tf` | Network, compute, storage |
| `backup.tf` | Recovery Services Vault, backup policy, protected VMs |
| `monitoring.tf` | Log Analytics, diagnostics, AMA, DCRs, alerts |
| `security.tf` | Defender for Cloud pricing, contact, workspace, policy |
| `rbac.tf` | Custom patch role and role assignments |
| `outputs.tf` | Values used by scripts and pipelines |

## Usage

```bash
cp terraform.tfvars.example terraform.tfvars
export TF_VAR_windows_admin_password='...'
terraform init -backend-config="resource_group_name=rg-tfstate" \
               -backend-config="storage_account_name=<sa>" \
               -backend-config="container_name=tfstate" \
               -backend-config="key=azops-dev.tfstate" \
               -backend-config="use_oidc=false"
terraform fmt -check -recursive
terraform validate
terraform plan -out=tfplan
terraform apply tfplan
```

## Notes

- `vault_storage_redundancy` must be set before the first backup. Changing it later is a disruptive operation.
- `prevent_deletion_if_contains_resources` is on, so a resource group that still holds resources cannot be destroyed by accident.
- `vm_backup_stop_protection_and_retain_data_on_destroy` keeps backup data when the VM is destroyed. Remove the vault's data with the portal or `az backup` once you are done.
- The "Allowed locations" policy is assigned at subscription scope. Add more regions to the list in `security.tf` if you deploy elsewhere.
