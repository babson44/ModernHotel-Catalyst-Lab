# 06 – Lift & shift: Hyper-V → Azure VMs (agentless)

<!-- journey:header -->
<sub>🗺️ [Journey](START-HERE.md) › [1 Prepare](00-prereqs.md) › [2 Deploy](01-deploy.md) › [3 Discover](02-discover-appliance.md) › [4 Assess](04-assess-business-case.md) › [5 Plan waves](05-wave-planning.md) › **6 Migrate** › [7 Code and AI](13-code-insights-modernize-cli.md)</sub>

| Stage | Needed for | Who | ⏳ Meanwhile you can |
|---|---|---|---|
| **6 Migrate** | 🟡 Optional deep dive · agentless rehost of any nested server | 👤 You + Catalyst (replication) | Initial replication takes 1–3 h: modernize the apps meanwhile |
<!-- /journey:header -->

> **Goal:** replicate the nested Hyper-V guests to Azure with **agentless Hyper-V migration**, run a **test migration** into an isolated subnet, then migrate – optionally to **Trusted Launch** or **Confidential VM** targets.
> **Time:** 30 min hands-on + 1–3 h initial replication (depends on guest disk sizes and NAT gateway throughput).
> **Product:** Azure Catalyst (formerly Azure Migrate).

## Feature status

| Capability | Status |
|---|---|
| Hyper-V agentless migration (provider on host) | GA |
| Target security type Trusted Launch | GA – default in the **Workloads** step |
| Target security type Confidential VM (incl. Gen1→Gen2 conversion) | Verify in portal / Learn |

## Flow

```mermaid
sequenceDiagram
  participant P as Azure portal (Catalyst)
  participant H as HV-HOST01 (Hyper-V host)
  participant A as Azure (vault + storage)
  P->>P: Manage → Server replication → Start replication (Hyper-V provider), create resources
  P-->>H: Download vault key file
  H->>H: Register-ReplicationProvider.ps1 -KeyFilePath
  H->>A: Provider registers host
  P->>A: Execute → Migrations → Start execution (max 10 VMs per batch)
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

> **Where things are in Catalyst:**
> - **Manage → Server replication** holds one-time setup, replication status, test migration and the final migrate.
> - **Execute → Migrations** is where you start a migration.
>
> You can also start it from a wave in [05b](05b-execute-waves.md).

### A. One-time setup: create the replication resources (portal)

**A1.** In the left menu, select **Manage → Server replication** → **Start replication**.

**A2. Specify intent:**
- *What do you want to migrate?* **Servers or virtual machines (VMs)**
- *Where do you want to migrate to?* **Azure VM**

**A3. How will you select workloads?** Under *other sources*, choose **From replication provider (Hyper-V)**. Then select the **link to set it up**.

**A4. Target region** = your lab region (e.g. Central US) → tick the confirmation box (**the region can't be changed later**) → **Create resources**. This creates a Recovery Services vault and takes 2–5 minutes.

**A5.** Under **Prepare Hyper-V host servers**, **download the registration key file** (`*.VaultCredentials`; valid **5 days**). Skip the provider download: the lab already has it at `C:\Lab\tools\AzureSiteRecoveryProvider.exe`.

### B. Register HV-HOST01 with the provider

**B1. Copy the key file to the host.** First create the folder: on HV-HOST01, run `mkdir C:\Lab\keys -Force` in PowerShell. Then the easiest way:
1. Open the downloaded file in Notepad on your laptop and copy all the text.
2. On HV-HOST01 (Bastion), open Notepad, paste, and save as **`C:\Lab\keys\hyperv.VaultCredentials`**.
3. In the *Save as type* list, pick **All files**, so Notepad doesn't add `.txt`.

**B2.** Open PowerShell **as Administrator** on the host and paste:

```powershell
cd C:\Lab\scripts
.\Register-ReplicationProvider.ps1 -KeyFilePath C:\Lab\keys\hyperv.VaultCredentials
```

It runs silently: `AzureSiteRecoveryProvider.exe /q /x:…` → `setupdr.exe /i` → `DRConfigurator.exe /r /Credentials <key file>`.

**B3.** Back in the portal, select **Finalize registration**. Wait up to **15 minutes** until **HV-HOST01** shows as registered.

### C. Start replication (Execute → Migrations)

**C1.** In the left menu, select **Execute → Migrations** → **Start execution**.

**C2. Specify intent:** **Servers or VMs** → **Azure VM**.

**C3. How will you select workloads?**

| Option | Use it when |
|---|---|
| **From an assessment** → `asmtgrandazurehotel` | ✅ **Recommended.** Sizes and disk types come from the assessment in [04](04-assess-business-case.md). |
| **From all inventory** | You want to pick servers by hand |

**C4. Discovery method** → choose the appliance **`mhcathvapp`** (Hyper-V) → **Continue**.

**C5. Workloads:**
- **Target VM security type**: **Trusted Launch** is the default and recommended. Use **Confidential** only for eligible Linux guests (see the table at the end).
- Select the VMs (**10 per batch** max): hotel-web, hotel-svc, hotel-sql, hotel-java, hotel-pg, hotel-files. **Not** the appliance.

**C6. Target settings:**

| Setting | Value |
|---|---|
| Subscription / region | Lab subscription / lab region |
| Resource group | lab RG (or a new `rg-<prefix>-migrated`) |
| Virtual network / subnet | `vnet-lz-<prefix>` / **`snet-migrated-vms`** (10.20.1.0/24) |
| Availability | No infrastructure redundancy required |
| Azure Hybrid Benefit | **No** (eval licences) |
| Secure boot | Leave **on** (default for Trusted Launch) |

**C7. Compute / Disks / Tags:** keep the assessment values → **Execute migration**. This starts **replication**, not the cutover.

### D. Watch replication and run a test migration (Manage → Server replication)

**D1.** In the left menu, select **Manage → Server replication**. Watch these columns: **Replication status**, **Replication health**, **Last sync**. Initial replication takes 1–3 hours.

**D2.** When hotel-web shows replicated, open its row menu **(…)** → **Test migration** → VNet `vnet-lz-<prefix>`, subnet **`snet-test-migration`** (10.20.2.0/24) → start.

**D3. Validate from HV-HOST01.** Peering connects the host to the test VM's 10.20.2.x IP:
- RDP or SSH to the test VM.
- `http://<test-ip>/health` should return `OK`.
- The database connection fails in isolation unless hotel-sql is also test-migrated. That's expected.

**D4.** Row menu **(…)** → **Clean up test migration**, and add a note.

### E. Migrate (cutover)

**E1.** In **Manage → Server replication**, select **Migrate** → select the servers.
- *Shut down virtual machines and perform a planned migration with no data loss* = **Yes**.
- Optional: **Target OS** upgrade (preview), e.g. WS2016 → WS2022.

**E2.** Once it's done, the VMs run in `snet-migrated-vms`. Optional: point DNS `modernhotel.lab` on the host to the new IPs.

**E3.** Row menu **(…)** → **Complete migration**. This stops replication and removes replication resources for that server; do it when you're satisfied.

> Other row actions: **Pause / Resume / Stop / Repair replication**.

📸 *Screenshot placeholder: Manage → Server replication with 6 VMs replicating, then migrated.*
## Security-upgrade targets

| Target | Requirements | Lab candidates |
|---|---|---|
| **Trusted Launch** | Gen2, supported OS, compatible size (e.g. Dsv5) | All guests (WS2016 Gen2, Ubuntu 22.04) – verify OS list |
| **Confidential VM** | CVM-eligible OS, DCasv5/ECasv5 sizes, confidential OS disk encryption; **CMK** needed for disks > 127 GB; Gen1→Gen2 conversion supported for eligible OS | hotel-java, hotel-pg (Ubuntu 22.04). WS2016 is likely **not** CVM-eligible – verify |

## Cleanup / cost

- Migrated VMs, disks and replication storage cost money – delete when done (`az vm delete`, then disks), and disable replication.
- Remove the host from the vault if you rebuild the lab.

## Learn

- [Migrate Hyper-V VMs (agentless)](https://learn.microsoft.com/azure/migrate/tutorial-migrate-hyper-v?view=migrate)
- [Execute server migrations](https://learn.microsoft.com/azure/migrate/execute-server-migrations?view=migrate)
- [Hyper-V migration support matrix](https://learn.microsoft.com/azure/migrate/migrate-support-matrix-hyper-v-migration)
- [Hyper-V migration architecture](https://learn.microsoft.com/azure/migrate/hyper-v-migration-architecture)
- [Trusted Launch](https://learn.microsoft.com/azure/virtual-machines/trusted-launch) · [Confidential VMs](https://learn.microsoft.com/azure/confidential-computing/confidential-vm-overview)

<!-- journey:footer -->

---

**✅ Done when:** a test migration boots in `snet-test-migration`, then the migrated VM runs in `snet-migrated-vms`.

| Previous | | Next |
|:---|:---:|---:|
| ↩️ [Back to the runbook](05b-execute-waves.md) | 🗺️ [Journey](START-HERE.md) | [06b – Agent-based (Wave 3)](06b-agent-based-physical.md) ➡️ |
<!-- /journey:footer -->
