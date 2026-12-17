# Maintenance and upgrade procedures

## Monthly
- Review Defender recommendations and secure score (`scripts/security/defender-baseline.sh`).
- Review admin group membership (`manage-entra-rbac.ps1 -Action Audit`) and remove leavers.
- Test one restore from backup.

## Patch cycle
1. Assess (`patch-vms.sh assess`) on Monday.
2. Apply to a non-production VM on Tuesday.
3. Apply to production in the agreed window (`patch-vms.sh install`).
4. Record results in the change log and close any failed items.

## VM size upgrade
```bash
az vm deallocate -g $RG -n $VM
az vm resize -g $RG -n $VM --size Standard_D2s_v5
az vm start -g $RG -n $VM
```
Update `vm_size` in `infra/terraform.tfvars` so Terraform matches the live state. Run a plan afterwards to confirm no drift.

## Ubuntu release upgrade (in place)
```bash
sudo apt update && sudo apt full-upgrade -y
sudo do-release-upgrade   # only after a verified backup
```
Prefer redeploying to a new image through Terraform instead of in-place upgrades on production VMs.

## Terraform drift check
```bash
cd infra && terraform plan -refresh-only -out=drift.tfplan
```
Investigate any change before accepting it.
