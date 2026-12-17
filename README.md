# Azure Administration Operations

A practical, end-to-end Azure administration project. It deploys a secured workload landing zone with Terraform, automates identity and RBAC with PowerShell, and provides scripts and runbooks for backup and disaster recovery, monitoring, security, patching, and troubleshooting.

[![terraform](https://github.com/your-org/azure-admin-operations/actions/workflows/terraform.yml/badge.svg)](.github/workflows/terraform.yml)

## What this project covers

| Area | Implementation | Location |
|---|---|---|
| VMs (Windows and Linux), VNets, NSGs, Storage Accounts | Terraform: Ubuntu 24.04 and Windows Server 2022 VMs, subnet NSG, storage with firewall and TLS 1.2 | `infra/main.tf` |
| Microsoft Entra ID, RBAC, users, permissions | PowerShell (Microsoft.Graph and Az): groups, users, memberships, role assignments, audit export; custom patch role in Terraform | `scripts/entra/manage-entra-rbac.ps1`, `infra/rbac.tf` |
| Azure Backup, Recovery Services Vault, Site Recovery | Vault, daily backup policy and protected VMs in Terraform; backup verification script; ASR procedure | `infra/backup.tf`, `scripts/backup/verify-backups.sh`, `docs/step-by-step-guide.md` Phase 6 |
| Monitoring with Azure Monitor and Log Analytics | Log Analytics workspace, Azure Monitor Agent, two Data Collection Rules, CPU alert, KQL library | `infra/monitoring.tf`, `scripts/monitoring/kql/` |
| Troubleshooting VM, network, storage, connectivity | Diagnostic scripts and a nine-scenario runbook | `scripts/troubleshooting/`, `docs/troubleshooting-runbook.md` |
| Security policies and Defender for Cloud | Defender Standard plans, security contact, Log Analytics integration, Allowed-locations Azure Policy | `infra/security.tf`, `scripts/security/defender-baseline.sh` |
| Patch management, upgrades, maintenance | Azure Update Manager wrapper (assess and install), upgrade procedures | `scripts/patching/patch-vms.sh`, `docs/operations-maintenance.md` |

## Architecture

The complete set of diagrams (solution, network, identity, backup and DR, monitoring, security, patch lifecycle) is in [`docs/architecture.md`](docs/architecture.md). Summary:

```mermaid
flowchart LR
    GH[GitHub + Actions OIDC] --> TF[Terraform]
    TF --> RG[Resource group]
    RG --> VNET[VNet + NSG + Subnet]
    VNET --> VMS[Linux VM + Windows VM]
    VMS --> SA[(Storage account)]
    VMS --> RSV[Recovery Services Vault]
    VMS --> LAW[(Log Analytics)]
    ENTRA[Entra group] -->|RBAC| RG
    DEF[Defender for Cloud] --> VMS
```

## Repository layout

```
azure-admin-operations/
├── .github/workflows/terraform.yml     CI: validate, plan on PR, apply on main (approval)
├── infra/                              Terraform (azurerm 4.x)
│   ├── providers.tf                    Provider and remote state backend
│   ├── variables.tf                    Inputs with validation
│   ├── main.tf                         RG, VNet, NSG, NICs, VMs, storage
│   ├── backup.tf                       Vault, backup policy, protected VMs
│   ├── monitoring.tf                   Log Analytics, AMA, DCRs, alerts
│   ├── security.tf                     Defender plans, contact, policy
│   ├── rbac.tf                         Custom role and group role assignments
│   ├── outputs.tf
│   └── terraform.tfvars.example
├── scripts/
│   ├── entra/manage-entra-rbac.ps1     Identity and RBAC automation
│   ├── troubleshooting/                diagnose-vm.sh, check-storage.sh
│   ├── backup/verify-backups.sh        Backup health and on-demand backup
│   ├── monitoring/kql/                 Ready-to-run KQL queries
│   ├── patching/patch-vms.sh           Assess and install patches
│   ├── security/defender-baseline.sh   Defender validation and reporting
│   └── README.md
├── docs/
│   ├── architecture.md                 Diagrams and design decisions
│   ├── step-by-step-guide.md           Phase-by-phase implementation
│   ├── troubleshooting-runbook.md      Scenarios, causes, fixes
│   └── operations-maintenance.md       Routine, patching and upgrade procedures
├── .gitignore
├── .editorconfig
└── README.md
```

## Prerequisites

- Azure subscription (Owner, or Contributor plus User Access Administrator)
- Entra ID role: Groups Administrator and User Administrator
- Azure CLI 2.60+, Terraform 1.6+, PowerShell 7.4+, Az and Microsoft.Graph modules, Git

## Quick start

```bash
# 1. Clone and sign in
git clone https://github.com/<your-org>/azure-admin-operations.git
cd azure-admin-operations
az login && az account set --subscription "<SUBSCRIPTION_ID>"

# 2. Create identity groups (PowerShell)
pwsh -File ./scripts/entra/manage-entra-rbac.ps1 -Action CreateGroup -GroupName grp-azops-admins

# 3. Configure and deploy
cd infra
cp terraform.tfvars.example terraform.tfvars   # edit values
export TF_VAR_windows_admin_password='<strong-password>'
terraform init
terraform plan -out=tfplan
terraform apply tfplan

# 4. Verify
terraform output
../scripts/troubleshooting/diagnose-vm.sh rg-azops-dev vm-azops-dev-lnx
```

For the full sequence with GitHub OIDC setup, state storage, Entra provisioning, Site Recovery, and cleanup, follow [`docs/step-by-step-guide.md`](docs/step-by-step-guide.md).

## Security notes

- No secrets are stored in the repository. Terraform variables marked sensitive come from environment variables or GitHub secrets.
- GitHub authenticates to Azure with OIDC federated credentials, not a client secret.
- Storage firewall, NSG rules and SSH/RDP restrictions limit access to a single administrative IP.
- Remove the public IPs and use Azure Bastion or VPN for production.

## Cost and cleanup

Running cost is roughly USD 60 to 90 per month for two B-series VMs, a Standard SSD OS disk each, backup storage, and Log Analytics ingestion at this scale. Stop VMs when not in use. Remove everything with `terraform destroy` after stopping backup protection (see Phase 10 of the guide).

## Disclaimer

This is a reference implementation for learning and as a starting point. Review API versions, SKUs, pricing and policy definitions against current Microsoft documentation before using in production. Test in a non-production subscription first.

## License

MIT (add a `LICENSE` file before publishing).
