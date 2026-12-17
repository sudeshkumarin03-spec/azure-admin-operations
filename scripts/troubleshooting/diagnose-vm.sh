#!/usr/bin/env bash
# Structured first-response diagnostics for an Azure VM.
# Usage: ./diagnose-vm.sh <resource-group> <vm-name> [remote-ip] [port]
#   remote-ip (optional): client IP to test with Network Watcher IP flow verify
#   port      (optional): destination port to test (default 22)
set -euo pipefail

RG="${1:?Usage: $0 <resource-group> <vm-name> [remote-ip] [port]}"
VM="${2:?vm name required}"
REMOTE_IP="${3:-}"
PORT="${4:-22}"
REPORT="diag-${VM}-$(date +%Y%m%d-%H%M%S).log"

log() { echo "[$(date +%H:%M:%S)] $*" | tee -a "$REPORT"; }
section() { echo "" | tee -a "$REPORT"; echo "== $* ==" | tee -a "$REPORT"; }

command -v az >/dev/null || { echo "Azure CLI (az) is required"; exit 1; }
az account show >/dev/null 2>&1 || { echo "Run 'az login' first"; exit 1; }

section "1. Power state"
az vm get-instance-view -g "$RG" -n "$VM" \
  --query "instanceView.statuses[?starts_with(code,'PowerState')].displayStatus" -o tsv | tee -a "$REPORT"

section "2. Guest agent (required for backup, extensions, run-command)"
az vm get-instance-view -g "$RG" -n "$VM" \
  --query "instanceView.vmAgent.statuses[0].{status:displayStatus,message:message}" -o json | tee -a "$REPORT"

section "3. Azure Resource Health"
SUB_ID=$(az account show --query id -o tsv)
az rest --method get \
  --url "https://management.azure.com/subscriptions/${SUB_ID}/resourceGroups/${RG}/providers/Microsoft.Compute/virtualMachines/${VM}/providers/Microsoft.ResourceHealth/availabilityStatuses/current?api-version=2024-02-01" \
  --query "properties.{availability:availabilityState,summary:summary,reason:reasonType}" -o json 2>/dev/null | tee -a "$REPORT" \
  || log "Resource Health query unavailable (check permissions or API version)."

section "4. Network interface, private IP and NSG"
NIC_ID=$(az vm show -g "$RG" -n "$VM" --query "networkProfile.networkInterfaces[0].id" -o tsv)
NIC_NAME=$(basename "$NIC_ID")
az network nic show -g "$RG" -n "$NIC_NAME" \
  --query "{nic:name, privateIp:ipConfigurations[0].privateIpAddress, subnet:ipConfigurations[0].subnet.id, publicIp:ipConfigurations[0].publicIpAddress.id, nsg:networkSecurityGroup.id}" \
  -o json | tee -a "$REPORT"
PRIVATE_IP=$(az network nic show -g "$RG" -n "$NIC_NAME" --query "ipConfigurations[0].privateIpAddress" -o tsv)

section "5. Effective inbound DENY rules (NIC level, all NSGs merged)"
az network nic list-effective-nsg -g "$RG" -n "$NIC_NAME" \
  --query "value[].effectiveSecurityRules[?direction=='Inbound' && access=='Deny'].{name:name,port:destinationPortRange,source:sourceAddressPrefix,priority:priority}" \
  -o table 2>/dev/null | tee -a "$REPORT" || log "Effective NSG unavailable (VM must be running)."

section "6. Listening / reachability test"
if [[ -n "$REMOTE_IP" ]]; then
  az network watcher test-ip-flow-verify -g "$RG" --vm "$VM" \
    --direction Inbound --protocol TCP \
    --local-ip "$PRIVATE_IP" --local-port "$PORT" \
    --remote-ip "$REMOTE_IP" --remote-port 50000 \
    -o json | tee -a "$REPORT" || log "IP flow verify failed (Network Watcher must exist in the region)."
else
  log "Skipped. Pass a remote IP as argument 3 to run IP flow verify."
fi

section "7. Installed VM extensions"
az vm extension list -g "$RG" --vm-name "$VM" --query "[].{name:name,state:provisioningState}" -o table | tee -a "$REPORT"

section "8. Boot diagnostics (last 40 lines)"
az vm boot-diagnostics get-boot-log -g "$RG" -n "$VM" 2>/dev/null | tail -n 40 | tee -a "$REPORT" \
  || log "Boot log unavailable (enable boot diagnostics on the VM)."

echo ""
echo "Diagnostics written to: $REPORT"
