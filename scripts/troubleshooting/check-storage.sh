#!/usr/bin/env bash
# Checks the storage account network posture and common access blockers.
# Usage: ./check-storage.sh <resource-group> <storage-account> [client-ip]
set -euo pipefail

RG="${1:?resource group}"
SA="${2:?storage account name}"
CLIENT_IP="${3:-}"

echo "== Network rule set =="
az storage account show -g "$RG" -n "$SA" \
  --query "{defaultAction:networkRuleSet.defaultAction, bypass:networkRuleSet.bypass, ipRules:networkRuleSet.ipRules[].ipAddressOrRange, vnetRules:networkRuleSet.virtualNetworkRules[].virtualNetworkResourceId, publicAccess:publicNetworkAccess, tls:minimumTlsVersion, httpsOnly:enableHttpsTrafficOnly}" -o json

if [[ -n "$CLIENT_IP" ]]; then
  echo "== Is client IP $CLIENT_IP allowed? =="
  ALLOWED=$(az storage account show -g "$RG" -n "$SA" --query "networkRuleSet.ipRules[?ipAddressOrRange=='$CLIENT_IP'] | length(@)" -o tsv)
  if [[ "$ALLOWED" -gt 0 ]]; then echo "YES - IP is in ipRules"; else echo "NO - add the IP or use a private endpoint"; fi
fi

echo "== Data-plane RBAC on the account =="
SA_ID=$(az storage account show -g "$RG" -n "$SA" --query id -o tsv)
az role assignment list --scope "$SA_ID" --query "[].{principal:principalName, role:roleDefinitionName}" -o table

echo "== Recent storage errors (Azure Monitor, last 1 hour, requires diagnostic logs) =="
echo "Run kql in scripts/monitoring/kql/ against the Log Analytics workspace."
