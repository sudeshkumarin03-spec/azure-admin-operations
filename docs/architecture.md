# Architecture

This document describes the Azure landing zone produced by the Terraform code in `infra/`, the identity model, and the operational flows (backup, monitoring, security, patching). Diagrams use Mermaid and render directly on GitHub.

## 1. Solution overview

```mermaid
flowchart LR
    Admin([Platform admin]) -->|Pull request| GH[GitHub repo]
    GH -->|Actions + OIDC| TF[Terraform pipeline]
    TF -->|Deploys| RG[(Resource group rg-azops-dev)]

    subgraph Identity [Microsoft Entra ID]
      Users[Users] --> Groups[Security group grp-azops-admins]
      Groups -->|RBAC| RG
    end

    subgraph Workload [Workload resource group]
      RG --> VNet[VNet 10.10.0.0/16]
      VNet --> Subnet[snet-app 10.10.1.0/24 + NSG]
      Subnet --> LVM[Linux VM Ubuntu 24.04]
      Subnet --> WVM[Windows Server 2022 VM]
      LVM --> SA[(Storage account)]
      WVM --> SA
      RSV[Recovery Services Vault] -. backup .-> LVM
      RSV -. backup .-> WVM
    end

    LVM -->|AMA + DCR| LAW[(Log Analytics workspace)]
    WVM -->|AMA + DCR| LAW
    RSV -->|Diagnostics| LAW
    LAW --> Alerts[Azure Monitor alerts] --> Action[Action group email]
    Defender[Microsoft Defender for Cloud] --> LVM
    Defender --> WVM
    Defender --> SA
```

## 2. Network topology

```mermaid
flowchart TB
    Internet((Internet))
    Admin[Admin workstation<br/>single public IP]

    Internet -. blocked by NSG rule 4000 .-> NSG
    Admin -->|SSH 22 / RDP 3389 only from admin IP| PIPL[Public IP Linux]
    Admin -->|RDP 3389| PIPW[Public IP Windows]

    subgraph VNet [vnet-azops-dev 10.10.0.0/16]
        subgraph Subnet [snet-app 10.10.1.0/24  service endpoint: Microsoft.Storage]
            NSG{{nsg-azops-dev-app}}
            LNX[vm-azops-dev-lnx<br/>10.10.1.x]
            WIN[vm-azops-dev-win<br/>10.10.1.y]
        end
    end

    PIPL --> LNX
    PIPW --> WIN
    NSG --- LNX
    NSG --- WIN
    LNX -->|Storage service endpoint| SA[(Storage account<br/>default action: Deny)]
    WIN -->|Storage service endpoint| SA
```

Key controls:
- **NSG** at subnet level. Explicit allow for SSH and RDP from `admin_public_ip` only, an internal HTTPS rule, and a deny for all other inbound Internet traffic.
- **Storage account** firewall defaults to `Deny`. Access is allowed from `snet-app` (service endpoint), from the admin IP, and from trusted Azure services.
- **Public IPs** are Standard SKU and static. For production, replace them with Azure Bastion or VPN/ExpressRoute and remove the public IPs.

## 3. Identity and access model

```mermaid
flowchart LR
    U1[jane@contoso.com] --> G1[grp-azops-admins]
    U2[ops-user@contoso.com] --> G1
    G1 -->|Reader| RG[Resource group]
    G1 -->|VM Patch Operator custom role| RG
    G1 -->|Backup Contributor| RSV[Recovery Services Vault]
    G1 -->|Storage Blob Data Reader| SA[Storage account]
    MI[VM system-assigned managed identity] -->|Future: Key Vault, Storage data roles| SA
```

Design principles:
- **Groups, not users.** Role assignments go to Entra security groups, so access changes are made by group membership.
- **Least privilege.** The custom `VM Patch Operator` role only allows start, restart, assess patches, and install patches. It cannot change networking or read data.
- **Data-plane vs control-plane.** `Reader` on the resource group does not grant blob access. The `Storage Blob Data Reader` role is assigned separately.
- **Managed identities** on both VMs remove the need for stored credentials when workloads call Azure services.

## 4. Backup and disaster recovery

```mermaid
sequenceDiagram
    participant Policy as Backup policy (daily 23:00 UTC)
    participant VM as Azure VM
    participant RSV as Recovery Services Vault
    participant Ops as Operator
    participant ASR as Azure Site Recovery
    participant DR as DR region

    Policy->>VM: Snapshot via backup extension
    VM->>RSV: Recovery point transferred
    RSV-->>Ops: Job status to Log Analytics (diagnostics)
    Ops->>RSV: Restore test (verify-backups.sh, Restore disk)
    Note over VM,ASR: Replication for DR (separate from backup)
    VM->>ASR: Continuous replication to DR region
    ASR->>DR: Recovery plan / test failover
    Ops->>ASR: Test failover in isolated network, then clean up
```

Backup and Site Recovery are different controls: backup protects against corruption, deletion and ransomware with point-in-time copies; Site Recovery keeps a warm replica for regional outages. Both use the same vault type, but ASR is configured in the portal or via REST (see `docs/step-by-step-guide.md`, Phase 6).

## 5. Monitoring pipeline

```mermaid
flowchart LR
    VM1[Linux VM] --> AMA1[Azure Monitor Agent]
    VM2[Windows VM] --> AMA2[Azure Monitor Agent]
    AMA1 --> DCR1[DCR linux: perf + syslog]
    AMA2 --> DCR2[DCR windows: perf + events]
    DCR1 --> LAW[(Log Analytics)]
    DCR2 --> LAW
    Plat[Platform metrics] --> AM[Metric alerts]
    AM --> AG[Action group]
    AG --> Mail[Email]
    LAW --> KQL[KQL queries in scripts/monitoring/kql]
    Vault[Vault diagnostics] --> LAW
    Activity[Activity log] --> LAW
```

Heartbeat, performance counters and syslog are collected through the DCRs. Metric alerts use platform metrics and need no agent. Log-based detections run from the KQL files.

## 6. Security posture

```mermaid
flowchart TB
    Sub[Subscription] --> Plans[Defender plans: VirtualMachines, StorageAccounts = Standard]
    Sub --> Policy[Azure Policy: Allowed locations]
    Plans --> Score[Secure score]
    Plans --> Recs[Recommendations]
    Plans --> Alerts[Security alerts]
    Recs --> Ops[Remediation backlog]
    Alerts --> Contact[Security contact email]
    Score --> Report[scripts/security/defender-baseline.sh]
```

## 7. Patch management lifecycle

```mermaid
stateDiagram-v2
    [*] --> Assess
    Assess --> Review: Report saved in patch-reports/
    Review --> Schedule: Approved window
    Review --> Assess: Nothing critical pending
    Schedule --> Install: Critical + Security classifications
    Install --> RebootCheck
    RebootCheck --> Verify: Reboot done or not required
    RebootCheck --> Rollback: Boot failure
    Verify --> [*]
    Rollback --> Restore: Restore from backup
    Restore --> [*]
```

## Design decisions

| Decision | Reason |
|---|---|
| Terraform (azurerm 4.x) as the source of truth | Repeatable, reviewable, drift-detectable. |
| OIDC from GitHub Actions | No long-lived client secret in GitHub. |
| Patch mode `AutomaticByPlatform` | Enables Azure Update Manager and safe reboot control. |
| Storage firewall `Deny` by default | Limits data exposure even if a key leaks. |
| Entra objects managed by PowerShell, not Terraform | Keeps identity changes auditable and avoids granting Terraform directory-write permissions. |
| Single Log Analytics workspace | One query surface for Monitor, Defender and Backup logs. |
