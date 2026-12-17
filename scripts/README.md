# Operational scripts

All scripts are idempotent where possible, print what they do, and write reports to the working directory. They require an authenticated Azure session (`az login` or `Connect-AzAccount`).

| Script | Language | Purpose | Example |
|---|---|---|---|
| `entra/manage-entra-rbac.ps1` | PowerShell 7 | Groups, users, memberships, RBAC assignments, audit CSV | `./manage-entra-rbac.ps1 -Action Audit -Scope /subscriptions/<id>` |
| `troubleshooting/diagnose-vm.sh` | Bash | VM state, agent, Resource Health, NSG, IP flow test, boot log | `./diagnose-vm.sh rg vm 203.0.113.10 22` |
| `troubleshooting/check-storage.sh` | Bash | Storage firewall, IP allow check, data-plane RBAC | `./check-storage.sh rg stname 203.0.113.10` |
| `backup/verify-backups.sh` | Bash | Protected VM status, failed jobs, on-demand backup | `./verify-backups.sh rg vault --backup-now vm` |
| `patching/patch-vms.sh` | Bash | Assess and install Critical and Security patches | `MAX_DURATION=PT2H ./patch-vms.sh install rg vm1` |
| `security/defender-baseline.sh` | Bash | Defender plans, secure score, high-severity findings | `./defender-baseline.sh` |
| `monitoring/kql/*.kql` | KQL | Heartbeat, CPU, failed logins, failed operations, backup failures | Paste into Log Analytics Logs |

## Requirements

- Azure CLI 2.60+ with the `az` commands used above (includes `az vm assess-patches` and `az vm install-patches`)
- `python3` (used by `patch-vms.sh` to parse JSON)
- PowerShell 7.4+ with `Az.Accounts`, `Az.Resources`, `Microsoft.Graph`

## Permissions

| Script | Minimum role |
|---|---|
| `manage-entra-rbac.ps1` | Groups Administrator, User Administrator (Entra); User Access Administrator (scope) |
| Troubleshooting scripts | Reader, plus Network Contributor for IP flow verify |
| `verify-backups.sh` | Backup Reader; Backup Contributor for `--backup-now` |
| `patch-vms.sh` | Custom `VM Patch Operator` role from `infra/rbac.tf` |
| `defender-baseline.sh` | Security Reader; Security Admin to change plans |

## Adding a script

1. Put it in the folder matching its area.
2. Start with a header comment: purpose, usage, required permissions.
3. Use `set -euo pipefail` in Bash and `$ErrorActionPreference = 'Stop'` in PowerShell.
4. Do not hard-code subscription IDs, IPs or passwords. Take them as parameters or environment variables.
5. Add a row to the table above.
