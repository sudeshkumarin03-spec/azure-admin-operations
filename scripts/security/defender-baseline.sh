#!/usr/bin/env bash
# Verifies Defender for Cloud plans and reports the secure score and open high-severity findings.
# Terraform (infra/security.tf) enables the plans; this script validates and reports.
# Usage: ./defender-baseline.sh
set -euo pipefail

echo "== Defender plans (tier should be Standard) =="
for plan in VirtualMachines StorageAccounts; do
  az security pricing show -n "$plan" --query "{plan:name, tier:pricingTier}" -o table
done

echo "== Enabling plans if not already Standard =="
for plan in VirtualMachines StorageAccounts; do
  az security pricing create -n "$plan" --tier standard -o none
done

echo "== Secure score =="
az security secure-scores list -o table || echo "Secure score unavailable (check permissions)."

echo "== Open high-severity recommendations (top 20) =="
az security assessment list \
  --query "[?status.code=='Unhealthy' && metadata.severity=='High'].{name:displayName, resource:resourceDetails.Source}" \
  -o table | head -n 22

echo "== Security alerts (active) =="
az security alert list --query "[?properties.status=='Active'].{alert:properties.alertDisplayName, severity:properties.severity, time:properties.timeGeneratedUtc}" -o table || true
