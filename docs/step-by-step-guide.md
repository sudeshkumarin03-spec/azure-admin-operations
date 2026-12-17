# Step-by-step implementation guide

This guide deploys the complete solution from an empty subscription. Estimated time: 2 to 3 hours for the first run. Estimated lab cost: about USD 60 to 90 per month if the VMs run continuously (shut them down when idle to reduce cost).

## Phase 0: Prerequisites

1. **Azure subscription** where you hold `Owner`, or `Contributor` plus `User Access Administrator`.
2. **Entra ID role** `Groups Administrator` and `User Administrator` (needed for Phase 2). Use the Global Administrator role only for the one-time tenant setup.
3. **Local tools**

   | Tool | Version | Install check |
   |---|---|---|
   | Azure CLI | 2.60+ | `az version` |
   | Terraform | 1.6+ | `terraform version` |
   | PowerShell | 7.4+ | `pwsh --version` |
   | Az + Microsoft.Graph modules | latest | `Get-Module -ListAvailable Az.Accounts, Microsoft.Graph` |
   | Git | 2.40+ | `git --version` |

   ```bash
   # Azure CLI on Ubuntu/Debian
   curl -sL https://aka.ms/InstallAzureCLIDeb | sudo bash
   # Terraform: https://developer.hashicorp.com/terraform/install
   # PowerShell 7: https://learn.microsoft.com/powershell/scripting/install/installing-powershell
   pwsh -Command "Install-Module Az.Accounts, Az.Resources, Microsoft.Graph -Scope CurrentUser -Force"
   ```

4. **Sign in and select the subscription**

   ```bash
   az login
   az account list -o table
   az account set --subscription "<SUBSCRIPTION_ID>"
   az provider register --namespace Microsoft.RecoveryServices
   az provider register --namespace Microsoft.Security
   az provider register --namespace Microsoft.OperationalInsights
   az provider register --namespace Microsoft.Insights
   ```

5. **Find your public IP** (this becomes `admin_public_ip`):

   ```bash
   curl -s https://ifconfig.me; echo
   ```

## Phase 1: Repository, remote state, and GitHub setup

1. **Create the repository** on GitHub (for example `azure-admin-operations`), then push the code:

   ```bash
   git init
   git add .
   git commit -m "Initial Azure administration project"
   git branch -M main
   git remote add origin https://github.com/<your-org>/azure-admin-operations.git
   git push -u origin main
   ```

2. **Create the Terraform state storage** (one time, outside the Terraform code so the state container exists before first run):

   ```bash
   RG_STATE=rg-tfstate
   SA_STATE=sttfstate$RANDOM$RANDOM
   az group create -n $RG_STATE -l eastus
   az storage account create -n $SA_STATE -g $RG_STATE -l eastus --sku Standard_LRS \
     --min-tls-version TLS1_2 --allow-blob-public-access false
   az storage container create -n tfstate --account-name $SA_STATE --auth-mode login
   echo "State storage account: $SA_STATE"
   ```

3. **Create an OIDC identity for GitHub** (no client secret is stored):

   ```bash
   APP_NAME=github-azops-oidc
   APP_ID=$(az ad app create --display-name $APP_NAME --query appId -o tsv)
   az ad sp create --id $APP_ID
   SUB_ID=$(az account show --query id -o tsv)
   TENANT_ID=$(az account show --query tenantId -o tsv)
   az role assignment create --assignee $APP_ID --role Contributor --scope /subscriptions/$SUB_ID
   az role assignment create --assignee $APP_ID --role "Storage Blob Data Contributor" \
     --scope $(az storage account show -n $SA_STATE -g $RG_STATE --query id -o tsv)

   # Federated credential for the main branch and pull requests
   az ad app federated-credential create --id $APP_ID --parameters '{
     "name": "github-main",
     "issuer": "https://token.actions.githubusercontent.com",
     "subject": "repo:<your-org>/azure-admin-operations:ref:refs/heads/main",
     "audiences": ["api://AzureADTokenExchange"]}'
   az ad app federated-credential create --id $APP_ID --parameters '{
     "name": "github-pr",
     "issuer": "https://token.actions.githubusercontent.com",
     "subject": "repo:<your-org>/azure-admin-operations:pull_request",
     "audiences": ["api://AzureADTokenExchange"]}'

   echo "AZURE_CLIENT_ID=$APP_ID"; echo "AZURE_TENANT_ID=$TENANT_ID"; echo "AZURE_SUBSCRIPTION_ID=$SUB_ID"
   ```

4. **Configure GitHub secrets and variables** (Settings > Secrets and variables > Actions):

   | Type | Name | Value |
   |---|---|---|
   | Secret | `AZURE_CLIENT_ID`, `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID` | from step 3 |
   | Secret | `SSH_PUBLIC_KEY` | contents of `~/.ssh/id_ed25519.pub` |
   | Secret | `ADMIN_PUBLIC_IP` | your IP from Phase 0 step 5 |
   | Secret | `WINDOWS_ADMIN_PASSWORD` | strong password (12+ chars, mixed case, digit, symbol) |
   | Secret | `ALERT_EMAIL`, `SECURITY_CONTACT_EMAIL` | notification addresses |
   | Secret | `OPS_GROUP_OBJECT_ID` | output of Phase 2 |
   | Variable | `TFSTATE_RG`, `TFSTATE_SA`, `ENVIRONMENT` | `rg-tfstate`, the storage account name, `dev` |

   Create a GitHub environment named `production` and add required reviewers. The apply job uses it.

## Phase 2: Microsoft Entra ID users, groups and RBAC

Run from the repo root with PowerShell 7.

```powershell
cd scripts/entra

# 1. Create the operations admin group
./manage-entra-rbac.ps1 -Action CreateGroup -GroupName "grp-azops-admins"

# 2. Create a cloud user (prints a one-time password, share it securely)
./manage-entra-rbac.ps1 -Action AddUser -UserPrincipalName "ops.engineer@<your-tenant>.onmicrosoft.com" -DisplayName "Ops Engineer"

# 3. Add the user to the group
./manage-entra-rbac.ps1 -Action AddMember -GroupName "grp-azops-admins" -UserPrincipalName "ops.engineer@<your-tenant>.onmicrosoft.com"

# 4. Read the group object ID (put this into the OPS_GROUP_OBJECT_ID secret)
Connect-MgGraph -Scopes Group.Read.All -NoWelcome
(Get-MgGroup -Filter "displayName eq 'grp-azops-admins'").Id
```

Verify the group exists in the Entra admin center: **Groups > All groups**.

## Phase 3: Configure variables and deploy infrastructure

Option A, local deployment (good for learning):

```bash
cd infra
cp terraform.tfvars.example terraform.tfvars
# edit terraform.tfvars: admin_public_ip, ssh_public_key, alert_email, security_contact_email, ops_group_object_id
export TF_VAR_windows_admin_password='<strong-password>'

terraform init \
  -backend-config="resource_group_name=rg-tfstate" \
  -backend-config="storage_account_name=<SA_STATE>" \
  -backend-config="container_name=tfstate" \
  -backend-config="key=azops-dev.tfstate" \
  -backend-config="use_oidc=false"   # local: uses az login credentials

terraform fmt -recursive
terraform validate
terraform plan -out=tfplan
terraform apply tfplan
terraform output
```

Option B, GitHub Actions (recommended): open a pull request. The `plan` job posts the plan in the logs. Merge to `main` and approve the `production` environment to apply.

## Phase 4: Verify the network, VMs and storage

```bash
RG=rg-azops-dev
az vm list -g $RG -d -o table                       # power state and IPs
az network nsg rule list -g $RG --nsg-name nsg-azops-dev-app -o table
ssh azureadmin@$(terraform -chdir=infra output -raw linux_public_ip)
```

Expected results:
- `ssh` from the admin IP succeeds. From any other IP it times out.
- `az storage account show -g $RG -n <SA> --query networkRuleSet.defaultAction` returns `"Deny"`.

Run the storage check:

```bash
./scripts/troubleshooting/check-storage.sh $RG <storage-account-name> $(curl -s https://ifconfig.me)
```

## Phase 5: Azure Monitor and Log Analytics

1. Wait 10 to 15 minutes for the agents to start sending data.
2. In the Azure portal, open the Log Analytics workspace `log-azops-dev` and choose **Logs**.
3. Run the queries from `scripts/monitoring/kql/`, for example:

   ```kusto
   Heartbeat | summarize LastSeen = max(TimeGenerated) by Computer | order by LastSeen desc
   ```

4. Confirm the alert rule `alert-azops-dev-lnx-cpu` exists under **Monitor > Alerts > Alert rules**. To test it, run a stress load on the Linux VM:

   ```bash
   az vm run-command invoke -g $RG -n vm-azops-dev-lnx --command-id RunShellScript \
     --scripts "sudo apt-get update -y && sudo apt-get install -y stress-ng && timeout 1200 stress-ng --cpu 0 --timeout 1000s &"
   ```

## Phase 6: Backup and Site Recovery

### 6a. Azure Backup (deployed by Terraform)

```bash
./scripts/backup/verify-backups.sh $RG rsv-azops-dev
./scripts/backup/verify-backups.sh $RG rsv-azops-dev --backup-now vm-azops-dev-lnx
```

Restore test (required before you trust the backup):

1. Portal: **Recovery Services vaults > rsv-azops-dev > Backup items > Azure Virtual Machine**.
2. Select the VM, then **Restore VM** > **Create new** or **Restore disks**.
3. Restore disks to a storage account in the same region under a test name. Attach the disk to a test VM and check the data.
4. Delete the test resources afterwards.

### 6b. Azure Site Recovery (replication to a DR region)

Site Recovery uses the same vault type. Use the portal for the initial setup and REST for verification.

1. Create a target resource group and VNet in the DR region (for example `westus2`).
2. Portal: **Recovery Services vault > Site Recovery > Azure virtual machines > Enable replication**. Select the source VM, the target region, the target resource group and network, and a replication policy (for example 24-hour recovery point retention).
3. Wait for initial replication to reach **Protected**.
4. Run a test failover into an isolated network (not the production subnet), validate the application, then clean up the test failover.
5. Verify replication health with REST (the `api-version` may change; check the current value in the Microsoft Learn ASR REST reference):

   ```bash
   SUB=$(az account show --query id -o tsv)
   az rest --method get --url "https://management.azure.com/subscriptions/$SUB/resourceGroups/$RG/providers/Microsoft.RecoveryServices/vaults/rsv-azops-dev/replicationFabrics?api-version=2024-04-01" -o json
   ```

## Phase 7: Defender for Cloud and security policy

1. Terraform already set the plans to Standard. Validate and report:

   ```bash
   ./scripts/security/defender-baseline.sh
   ```

2. Portal: **Microsoft Defender for Cloud > Recommendations**. Filter by severity High and assign owners.
3. Review **Regulatory compliance** and assign the built-in initiative that matches your framework (for example Microsoft cloud security benchmark, which is on by default).
4. Check the Azure Policy compliance result for the "Allowed locations" assignment under **Policy > Compliance**.

## Phase 8: Patch management and maintenance

1. Assess all VMs (safe, read-only):

   ```bash
   ./scripts/patching/patch-vms.sh assess $RG
   ```

2. Review the JSON reports in `patch-reports/<timestamp>/`.
3. Install approved patches in a maintenance window:

   ```bash
   MAX_DURATION=PT2H REBOOT=IfRequired ./scripts/patching/patch-vms.sh install $RG vm-azops-dev-lnx
   ```

4. Schedule recurring maintenance in the portal under **Azure Update Manager > Maintenance configurations**. The schedule is a stored definition, so it survives script runs.
5. Kernel and OS upgrades: take an on-demand backup first (`verify-backups.sh --backup-now`), then apply upgrades in a test VM before production.

## Phase 9: Troubleshooting drills

Run the diagnostic script against a VM and check the report:

```bash
./scripts/troubleshooting/diagnose-vm.sh $RG vm-azops-dev-lnx $(curl -s https://ifconfig.me) 22
```

Then follow `docs/troubleshooting-runbook.md` for each scenario. Practise at least two scenarios before go-live: an NSG block and a stopped VM.

## Phase 10: Operations checklist and cleanup

Operations checklist (weekly):
- [ ] Failed backup jobs = 0
- [ ] Defender high-severity recommendations reviewed
- [ ] Patch assessment run, critical patches scheduled
- [ ] Admin group membership reviewed (`manage-entra-rbac.ps1 -Action Audit`)
- [ ] Alerts tested and routing verified

Cleanup (removes everything; the vault will keep soft-deleted data for 14 days):

```bash
cd infra
terraform destroy
az backup vault backup-properties show -n rsv-azops-dev -g $RG   # confirm no protected items remain
```

If the destroy fails on the vault, stop backup protection first, then retry: `az backup protection disable --backup-management-type AzureIaasVM ...`.
