#!/usr/bin/env bash
# Backup health check: protected items, failed jobs, and optional on-demand backup.
# Usage:
#   ./verify-backups.sh <resource-group> <vault-name>
#   ./verify-backups.sh <resource-group> <vault-name> --backup-now <vm-name>
set -euo pipefail

RG="${1:?resource group}"
VAULT="${2:?vault name}"
ACTION="${3:-}"
VM_FOR_BACKUP="${4:-}"

echo "== Protected VMs in vault $VAULT =="
az backup item list -g "$RG" -v "$VAULT" --backup-management-type AzureIaasVM \
  --query "[].{vm:properties.friendlyName, protectionState:properties.protectionState, lastBackup:properties.lastBackupTime, health:properties.healthStatus}" \
  -o table

echo "== Failed backup jobs in the last 7 days =="
az backup job list -g "$RG" -v "$VAULT" --status Failed \
  --query "[].{operation:properties.operation, vm:properties.entityFriendlyName, status:properties.status, started:properties.startTime}" \
  -o table

if [[ "$ACTION" == "--backup-now" ]]; then
  [[ -n "$VM_FOR_BACKUP" ]] || { echo "Provide the VM name after --backup-now"; exit 1; }
  echo "== Triggering on-demand backup for $VM_FOR_BACKUP =="
  ITEM=$(az backup item list -g "$RG" -v "$VAULT" --backup-management-type AzureIaasVM \
    --query "[?properties.friendlyName=='$VM_FOR_BACKUP'].name | [0]" -o tsv)
  CONTAINER=$(az backup item list -g "$RG" -v "$VAULT" --backup-management-type AzureIaasVM \
    --query "[?properties.friendlyName=='$VM_FOR_BACKUP'].properties.containerName | [0]" -o tsv)
  RETAIN_UNTIL=$(date -d '+30 days' +%d-%m-%Y)
  az backup protection backup-now -g "$RG" -v "$VAULT" \
    --backup-management-type AzureIaasVM --workload-type VM \
    --container-name "$CONTAINER" --item-name "$ITEM" --retain-until "$RETAIN_UNTIL"
fi
