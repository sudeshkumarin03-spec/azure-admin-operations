#!/usr/bin/env bash
# Azure Update Manager wrapper: assess or install patches on VMs in a resource group.
#
# Usage:
#   ./patch-vms.sh assess  <resource-group> [vm1 vm2 ...]
#   ./patch-vms.sh install <resource-group> [vm1 vm2 ...]
#
# Environment overrides:
#   MAX_DURATION   ISO-8601 duration for install window (default PT2H)
#   REBOOT         IfRequired | Never | Always (default IfRequired)
set -euo pipefail

MODE="${1:?Usage: $0 assess|install <resource-group> [vm...]}"
RG="${2:?resource group required}"
shift 2 || true

MAX_DURATION="${MAX_DURATION:-PT2H}"
REBOOT="${REBOOT:-IfRequired}"
REPORT_DIR="patch-reports/$(date +%Y%m%d-%H%M%S)"
mkdir -p "$REPORT_DIR"

if [[ $# -gt 0 ]]; then
  VMS=("$@")
else
  mapfile -t VMS < <(az vm list -g "$RG" --query "[].name" -o tsv)
fi

[[ ${#VMS[@]} -eq 0 ]] && { echo "No VMs found in $RG"; exit 0; }
echo "Targets: ${VMS[*]}"

assess_vm() {
  local vm="$1"
  echo "-> Assessing $vm"
  az vm assess-patches -g "$RG" -n "$vm" -o json > "$REPORT_DIR/assess-${vm}.json"
  python3 - "$REPORT_DIR/assess-${vm}.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
print(f"   critical/security pending: {d.get('criticalAndSecurityPatchCount', 'n/a')}, "
      f"other pending: {d.get('otherPatchCount', 'n/a')}, reboot pending: {d.get('rebootPending', 'n/a')}")
PY
}

install_vm() {
  local vm="$1"
  echo "-> Installing patches on $vm (window $MAX_DURATION, reboot: $REBOOT)"
  az vm install-patches -g "$RG" -n "$vm" \
    --maximum-duration "$MAX_DURATION" \
    --reboot-setting "$REBOOT" \
    --classifications-to-include-linux Critical Security \
    --classifications-to-include-windows Critical Security UpdateRollup \
    -o json > "$REPORT_DIR/install-${vm}.json"
  echo "   status: $(python3 -c "import json,sys;print(json.load(open(sys.argv[1])).get('status','unknown'))" "$REPORT_DIR/install-${vm}.json")"
}

case "$MODE" in
  assess)
    for vm in "${VMS[@]}"; do assess_vm "$vm"; done
    ;;
  install)
    read -r -p "Install patches on ${#VMS[@]} VM(s) in $RG now? [y/N] " ans
    [[ "$ans" =~ ^[Yy]$ ]] || { echo "Aborted."; exit 1; }
    for vm in "${VMS[@]}"; do install_vm "$vm"; done
    ;;
  *)
    echo "Unknown mode: $MODE (use assess or install)"; exit 1 ;;
esac

echo "Reports saved in $REPORT_DIR"
