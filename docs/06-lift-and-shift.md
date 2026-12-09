# 06 – Lift & shift: Hyper-V → Azure VMs (agentless)

> **Goal:** replicate the nested Hyper-V guests to Azure with **agentless Hyper-V migration**, run a **test migration** into an isolated subnet, then migrate – optionally to **Trusted Launch** or **Confidential VM** targets.
> **Time:** 30 min hands-on + 1–3 h initial replication (depends on guest disk sizes and NAT gateway throughput).
> **Product:** Azure Catalyst (formerly Azure Migrate).

| ← Prev | [05 – Waves](05-wave-planning.md) | Next → | [06b – Agent-based](06b-agent-based-physical.md) |
|---|---|---|---|

## Feature status

| Capability | Status |
|---|---|
| Hyper-V agentless migration (provider on host) | GA |
| Target security type Trusted Launch | GA – verify option in replicate wizard |
| Target security type Confidential VM (incl. Gen1→Gen2 conversion) | Verify in portal / Learn |

## Flow

```mermaid
sequenceDiagram
  participant P as Azure portal (Catalyst)
  participant H as HV-HOST01 (Hyper-V host)
  participant A as Azure (vault + storage)
  P->>P: Discover (Yes, with Hyper-V), pick target region, create resources
  P-->>H: Download vault key file
  H->>H: Register-ReplicationProvider.ps1 -KeyFilePath
  H->>A: Provider registers host
  P->>A: Replicate (max 10 VMs per batch)
  H->>A: Initial + delta replication
  P->>A: Test migration into snet-test-migration
  P->>A: Migrate into snet-migrated-vms
```

## Prerequisites

- Guests meet the support matrix (done by the lab): Gen2 with **Secure Boot OFF** (UEFI Secure Boot not supported), no BitLocker, no shared/pass-through disks, no NFS; RDP enabled for **Public** profile + SAN policy **OnlineAll** on Windows; `sshd` on Linux.
- The provider is already downloaded: `C:\Lab\tools\AzureSiteRecoveryProvider.exe` (https://aka.ms/downloaddra).
- **Do not** install the replication provider on the discovery appliance VM – it goes on the **host**.
- Role: Azure Migrate Owner or the *Execute* expert role on the project + Contributor on the landing-zone RG.

## Steps

### A. Prepare replication (portal)

1. Catalyst project → **Migrate / Execute → Servers** → **Discover** (in the migration tool) → *Are your machines virtualized?* **Yes, with Hyper-V** (labels may differ – verify in portal).
2. **Target region** = lab region → confirm (cannot change later) → **Create resources** (~2–5 min).
3. Step 1 *Prepare Hyper-V host servers*: **Download** the registration **key file** (`*.VaultCredentials`). You can skip the provider download.

### B. Register the host

1. Copy the key file to the host (Bastion native client RDP clipboard/file copy, or open it in Notepad on your laptop, copy text, paste into Notepad on the host) → save as `C:\Lab\keys\hyperv.VaultCredentials`.
2. Elevated PowerShell on the host, in the lab scripts folder:
   ```powershell
   .\Register-ReplicationProvider.ps1 -KeyFilePath C:\Lab\keys\hyperv.VaultCredentials
   ```
   It runs silently: `AzureSiteRecoveryProvider.exe /q /x:.\Temp\Extracted` → `setupdr.exe /i` → `DRConfigurator.exe /r /Credentials <key file>`.
3. Portal → **Finalize registration**. Wait ~15 min until `HV-HOST01` shows as registered and VMs are listed.

### C. Replicate

1. **Replicate** → source **Hyper-V** → select VMs (≤ **10 per batch**): hotel-web, hotel-svc, hotel-sql, hotel-java, hotel-pg, hotel-files (not the appliance).
2. **Import assessment settings** from the Azure VM assessment in [04](04-assess-business-case.md) (sizes, disk types).
3. Target settings:

| Setting | Value |
|---|---|
| Resource group | lab RG (or `rg-<prefix>-migrated`) |
| Virtual network / subnet | `vnet-lz-<prefix>` / **`snet-migrated-vms`** (10.20.1.0/24) |
| Security type | **Trusted Launch** (Secure Boot on by default) – or Standard |
| Availability | No infrastructure redundancy |
| Azure Hybrid Benefit | Yes if you have licences (eval guests: No) |

4. Review → **Replicate**. Monitor **Replicating machines** → *Protected* / initial replication 100 %.

### D. Test migration

1. Replicating machines → hotel-web → **Test migration** → VNet `vnet-lz-<prefix>` subnet **`snet-test-migration`** (10.20.2.0/24).
2. Validate: Bastion is in the on-prem VNet – peering lets you RDP/SSH from the host to the test VM's 10.20.2.x IP; `http://<ip>/health` → `OK` (DB connection fails in isolation unless hotel-sql is also test-migrated – expected).
3. **Clean up test migration** and record notes.

### E. Migrate

1. **Migrate** → *Shut down virtual machines and perform a planned migration with no data loss* = **Yes**.
2. After completion: VMs run in `snet-migrated-vms`. Update DNS `modernhotel.lab` on the host to the new IPs if you want the remaining on-prem guests to use them.
3. **Complete migration** (stops replication) when satisfied.

📸 *Screenshot placeholder: Replicating machines showing 6 VMs "Protected", then migrated VMs list.*

## Security-upgrade targets

| Target | Requirements | Lab candidates |
|---|---|---|
| **Trusted Launch** | Gen2, supported OS, compatible size (e.g. Dsv5) | All guests (WS2016 Gen2, Ubuntu 22.04) – verify OS list |
| **Confidential VM** | CVM-eligible OS, DCasv5/ECasv5 sizes, confidential OS disk encryption; **CMK** needed for disks > 127 GB; Gen1→Gen2 conversion supported for eligible OS | hotel-java, hotel-pg (Ubuntu 22.04). WS2016 is likely **not** CVM-eligible – verify |

## Cleanup / cost

- Migrated VMs, disks and replication storage cost money – delete when done (`az vm delete`, then disks), and disable replication.
- Remove the host from the vault if you rebuild the lab.

## Learn

- [Migrate Hyper-V VMs (agentless)](https://learn.microsoft.com/azure/migrate/tutorial-migrate-hyper-v)
- [Hyper-V migration support matrix](https://learn.microsoft.com/azure/migrate/migrate-support-matrix-hyper-v-migration)
- [Hyper-V migration architecture](https://learn.microsoft.com/azure/migrate/hyper-v-migration-architecture)
- [Trusted Launch](https://learn.microsoft.com/azure/virtual-machines/trusted-launch) · [Confidential VMs](https://learn.microsoft.com/azure/confidential-computing/confidential-vm-overview)
