# Troubleshooting runbook

Use this runbook for Azure VM, networking, storage and connectivity incidents. Each scenario lists the symptom, the quick checks, the likely causes, and the fix. Run `scripts/troubleshooting/diagnose-vm.sh` first to collect state.

## Triage order

1. Is the platform healthy? (Azure status page and Resource Health)
2. Is the VM running and its agent responding?
3. Is the network path open? (NSG, route, public IP, OS firewall)
4. Is the workload healthy? (service, disk, memory, CPU)
5. Are logs telling a story? (Activity log, Log Analytics, boot diagnostics)

## Scenario 1: Cannot connect to a VM over SSH or RDP

**Symptom:** connection timed out, or connection refused.

```bash
RG=rg-azops-dev; VM=vm-azops-dev-lnx
az vm get-instance-view -g $RG -n $VM --query "instanceView.statuses[1].displayStatus" -o tsv
az network nic list-effective-nsg -g $RG -n <nic-name> -o table
az network watcher test-ip-flow-verify -g $RG --vm $VM --direction Inbound --protocol TCP \
  --local-ip <private-ip> --local-port 22 --remote-ip <your-ip> --remote-port 50000
```

| Cause | How to confirm | Fix |
|---|---|---|
| VM stopped or deallocated | power state is not `VM running` | `az vm start -g $RG -n $VM` |
| Your IP changed | `curl ifconfig.me` differs from the NSG source | Update `admin_public_ip` and apply, or update the NSG rule |
| NSG deny rule matches first | IP flow verify returns `Deny` with the rule name | Correct priority or source, redeploy with Terraform |
| OS firewall (ufw/Windows Firewall) | `sudo ufw status` on the VM; `Get-NetFirewallProfile` on Windows | Allow the port locally |
| sshd or RDP service stopped | `az vm run-command invoke --command-id RunShellScript --scripts "systemctl status ssh"` | Restart the service |
| Public IP missing | `az network public-ip show` returns nothing | Reattach the public IP in Terraform |

## Scenario 2: VM is running but the application is slow

```bash
az monitor metrics list --resource $(az vm show -g $RG -n $VM --query id -o tsv) \
  --metric "Percentage CPU" "Available Memory Bytes" --interval PT5M -o table
```

Use `scripts/monitoring/kql/high-cpu-5min.kql` in Log Analytics to see the trend by machine. If CPU is high, check the process list with run-command. If disk is the bottleneck, check the OS disk IOPS limit for the SKU in the Azure docs and consider a larger size or a Premium disk. Resize the VM with `az vm resize` after the VM is deallocated.

## Scenario 3: Storage access denied (403 AuthorizationFailure)

Two separate causes produce 403 errors. Check both.

1. **Network rules.** Run `scripts/troubleshooting/check-storage.sh`. If the caller IP is not in `ipRules` and the subnet is not in `virtualNetworkRules`, add the IP or the subnet. Terraform manages this in `infra/main.tf`.
2. **RBAC data plane.** A user with `Reader` cannot read blobs. Assign `Storage Blob Data Reader` or `Storage Blob Data Contributor`. Role changes can take up to 5 minutes to propagate.

Shared key or SAS errors: confirm the key was not rotated and the SAS token is not expired.

## Scenario 4: DNS name does not resolve

```bash
az network nic show -g $RG -n <nic> --query "ipConfigurations[0].privateIpAddress"
az network vnet show -g $RG -n vnet-azops-dev --query "dhcpOptions.dnsServers"
```

Inside the VM: `resolvectl status` (Linux) or `Resolve-DnsName <host>` (Windows). An empty custom DNS list means Azure DNS is used. A custom DNS server that is down causes timeouts. Fix the DNS server or remove it from the VNet.

## Scenario 5: Backup job failed

```bash
./scripts/backup/verify-backups.sh $RG rsv-azops-dev
```

Common causes:

| Error or symptom | Cause | Fix |
|---|---|---|
| `VMAgentStatusCommunicationError` | Guest agent not running or cannot reach Azure | Restart the agent (`systemctl restart walinuxagent` or restart `WindowsAzureGuestAgent`), check outbound 168.63.129.16 |
| `ExtensionSnapshotBitlockerError` or snapshot timeout | Snapshot extension stuck or VM under heavy I/O | Restart the VM during the window, or move the backup time |
| `UserErrorVmNotInDesiredState` | VM is stopped or deleted | Start the VM, or stop protection with retained data |
| `InternetConnectivityError` | Outbound blocked by NSG or firewall | Allow `AzureCloud` service tag outbound |

Verify after the fix with `--backup-now`.

## Scenario 6: Monitoring shows no data for a VM

```kusto
Heartbeat | where Computer == "vm-azops-dev-lnx" | take 5
```

If empty:
1. Check the agent extension: `az vm extension list -g $RG --vm-name $VM -o table`. Look for `AzureMonitorLinuxAgent` with `Succeeded`.
2. Check the DCR association: portal **Monitor > Data collection rules > dcr-azops-dev-lnx > Resources**. The VM must be listed.
3. Check the VM's managed identity. The agent uses it to send data.
4. Check the agent log on the VM: `/var/opt/microsoft/azuremonitoragent/log/mdsd.err`.

## Scenario 7: Patch installation failed

```bash
az vm show -g $RG -n $VM --query "osProfile.linuxConfiguration.patchSettings" -o json
az vm assess-patches -g $RG -n $VM -o json
```

| Symptom | Cause | Fix |
|---|---|---|
| Install stops at maximum duration | Window too short for the update set | Increase `MAX_DURATION` or split by classification |
| Reboot required but disabled | `REBOOT=Never` | Use `IfRequired` in a window that allows restart |
| Linux apt lock errors | Another process holds the lock | `sudo fuser -v /var/lib/dpkg/lock-frontend`, wait, then retry |
| Windows update stuck | Pending reboot or broken component store | Reboot, then run `DISM /Online /Cleanup-Image /RestoreHealth` |

## Scenario 8: Unexpected reboot or VM will not boot

1. `az vm boot-diagnostics get-boot-log -g $RG -n $VM` (Linux and Windows).
2. Check Resource Health for a platform event (host maintenance, unplanned host failure).
3. If the OS disk is corrupt, restore from backup: **Restore disks**, then swap the OS disk with `az vm update --os-disk`.

## Scenario 9: Access changes are not taking effect

- Confirm the user is in the group: `./scripts/entra/manage-entra-rbac.ps1 -Action Audit -Scope <scope>`.
- Group membership changes can take up to 30 minutes to reach all tokens. Sign out and back in to refresh the token.
- Confirm the role assignment exists at the right scope. A `Reader` role on a resource group does not cover the subscription.

## Escalation

| Severity | Example | Response |
|---|---|---|
| P1 | Production down, data loss risk | Page the on-call engineer, open a Microsoft support case with Severity A |
| P2 | Degraded service, workaround exists | Work the runbook, notify stakeholders within 1 hour |
| P3 | Non-urgent fault | Create a ticket, fix in the next maintenance window |
