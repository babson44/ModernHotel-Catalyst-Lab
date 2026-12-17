# 06b – Agent-based migration of a "physical" server

<!-- journey:header -->
<sub>🗺️ [Journey](START-HERE.md) › [1 Prepare](00-prereqs.md) › [2 Deploy](01-deploy.md) › [3 Discover](02-discover-appliance.md) › [4 Assess](04-assess-business-case.md) › [5 Plan waves](05-wave-planning.md) › **6 Migrate** › [7 Code and AI](13-code-insights-modernize-cli.md)</sub>

| Stage | Needed for | Who | ⏳ Meanwhile you can |
|---|---|---|---|
| **6 Migrate** | 🟢 Deep dive for **Wave 3** · path B | 👤 You + Catalyst (replication) | Replication takes 1–3 h: work on [14](14-ai-agent-foundry.md) meanwhile |
<!-- /journey:header -->

> **Goal:** demonstrate **agent-based** migration (replication appliance + Mobility service) using `hotel-legacy-phys`, the legacy reporting server.
> **Time:** 60–90 min hands-on + replication time.
> **Product:** Azure Catalyst (formerly Azure Migrate).

> ⚠️ **Honesty note.** `hotel-legacy-phys` is an **Azure VM pretending to be a physical server**. Catalyst's documented agent-based scope is **on-premises physical servers and other clouds (AWS, GCP, …)** – migrating an Azure VM this way is a **lab simulation** only. Recommended demo endings:
> 1. Stop at **"replication healthy + test migration"**, or
> 2. Replicate to a **different region / subscription landing zone** so you are not migrating "into itself".
> Never present this as a supported Azure-to-Azure method (use Azure Site Recovery / Azure Resource Mover for that).

## Feature status

| Capability | Status |
|---|---|
| Agent-based migration (physical/other clouds), modernized replication appliance | GA |
| Migrating an Azure VM as "physical" | **Not a supported scenario – simulation** |

## Lab values

| Item | Value |
|---|---|
| Source server | `hotel-legacy-phys` (`HOTEL-PHYS01`), WS2016, **10.10.2.4**, `snet-physical`; legacy web in `Xml` reporting mode |
| Deployed when | `deployPhysicalServer=true` (default) |
| Replication appliance | `targets/replication-appliance.bicep` → `snet-replication` (10.10.3.0/24) |
| Appliance spec (Learn, modernized) | WS2022 Desktop Experience, 8 vCPU, 16–32 GB RAM, 80 GB OS + **620 GB** data disk, ports **443 / 9443**, static IP/FQDN |

> Do **not** co-locate the replication appliance with the discovery appliance.

## Steps

> **Where things are in Catalyst:**
> - **Manage → Server replication → Start replication** is the one-time replication appliance setup.
> - **Execute → Migrations → Start execution** starts replication.
> - **Manage → Server replication** handles test migration and migrate.
>
> `hotel-legacy-phys` is **not** in your Discover inventory. The Hyper-V appliance can't see it, and that's expected. You add it to the **replication appliance** by IP in step D.

### A. Deploy the replication appliance VM

From Cloud Shell (Bash) or a terminal with `az` signed in, run this. Replace `<rg>`, `<prefix>` (e.g. `mhcat`) and the password:

```bash
az deployment group create -g <rg> \
  -f targets/replication-appliance.bicep \
  -p namePrefix=<prefix> adminPassword='<lab password>'
```

This creates `vm-<prefix>-repl` (computer name **REPL-APPL01**, WS2022, **10.10.3.4**, 8 vCPU, 620 GB cache disk). See [targets/README.md](../targets/README.md). It needs about 8 vCPU of DSv5 quota.

### B. Create the replication resources and get the key (portal)

**B1.** In the left menu, select **Manage → Server replication** → **Start replication**.

**B2. Specify intent:** **Servers or virtual machines (VMs)** → **Azure VM**.

**B3. How will you select workloads?** Under **Other sources**, choose **From replication appliance (Physical or Others)** → select the **link** to start the setup. The virtualization type is pre-filled as **Physical**.

**B4. Target region** → tick **Confirm that the target region for migration is …** → **Create resources**. This creates the Recovery Services vault. If you already did [06 §A](06-lift-and-shift.md) in the same project, the region is already fixed.

**B5.** Keep this page open. You need two things from it:
- the **installers** download (or use https://aka.ms/V2ARcmApplianceCreationPowershellZip)
- the **Azure Catalyst replication appliance key**: select copy

### C. Install and register the replication appliance

**C1.** Connect with **Bastion** to `vm-<prefix>-repl` as `labadmin` with the lab password.

**C2.** Bring the 620 GB cache disk online. Open PowerShell **as Administrator** and paste:

```powershell
Get-Disk | Where-Object PartitionStyle -eq 'RAW' | Initialize-Disk -PartitionStyle GPT -PassThru | New-Partition -AssignDriveLetter -UseMaximumSize | Format-Volume -FileSystem NTFS -NewFileSystemLabel ReplCache -Confirm:$false
```

**C3.** Download and run the installer in the same PowerShell window. It takes 20–40 minutes:

```powershell
$ProgressPreference='SilentlyContinue'; mkdir C:\ReplAppliance -Force | Out-Null; cd C:\ReplAppliance
Invoke-WebRequest https://aka.ms/V2ARcmApplianceCreationPowershellZip -OutFile appliance.zip -UseBasicParsing
Expand-Archive appliance.zip . -Force
Set-ExecutionPolicy -Scope Process Bypass -Force
.\DRInstaller.ps1
```

If `DRInstaller.ps1` isn't at the top of the folder, run `Get-ChildItem -Recurse DRInstaller.ps1` and `cd` there first.

**C4.** **Microsoft Azure Appliance Configuration Manager** opens by itself when the installer finishes:
1. Wait for the prerequisite checks (internet, time sync, policies) to pass → review components → **Continue**.
2. **Connectivity**: choose **FQDN** (`REPL-APPL01`) or **NAT IP** **10.10.3.4** → **Save** → **Continue**.
3. **Friendly name of appliance**: `mhcatrepl`. It **can't be changed** later.
4. Paste the **replication appliance key** from step B5 → **Login**. A code appears; open `https://microsoft.com/devicelogin`, enter it within **5 minutes**, and sign in with your Azure account.
5. The subscription, resource group and Recovery Services vault are shown → **Continue**.

### D. Add hotel-legacy-phys to the appliance

Still in the Configuration Manager → expand **Provide Physical Server Details**.

**D1.** **Add Credentials** → **Add**:

| Field | Value |
|---|---|
| Operating System | **Windows** |
| Friendly name | `physadmin` |
| Username | `labadmin` |
| Password | **the lab password** |

**D2.** **Add Server** → IP **`10.10.2.4`** → credential **`physadmin`** → **Add**.

> The **Mobility service** (the replication agent) is **push-installed** on hotel-legacy-phys when you start replication in E. You don't install anything by hand. The lab already enabled what push install needs on that server: File & Printer Sharing, WMI, and `LocalAccountTokenFilterPolicy=1`. Push-install failed? See *Manual Mobility install* below.

### E. Start replication (Execute → Migrations)

**E1.** In the left menu, select **Execute → Migrations** → **Start execution**.

**E2. Specify intent:** **Servers or VMs** → **Azure VM**.

**E3. How will you select workloads?** → **From a replication appliance (Physical or others)**.

**E4. Workloads:**
- Target VM security type: **Trusted Launch** (default), or **Standard**.
- Replication appliance: **`mhcatrepl`**.
- **Guest credentials**: **`physadmin`**. This is used for the push install.
- Select **hotel-legacy-phys** (10.10.2.4) → **Next**.

**E5. Target settings:**
- Preferably a **different region or subscription** landing zone (see the honesty note); otherwise `vnet-lz-<prefix>` / `snet-migrated-vms`.
- Keep the default cache storage account.
- Azure Hybrid Benefit **No**; no infrastructure redundancy.

**E6. Compute / Disks / Tags** → **Execute migration**.

### F. Test migration (Manage → Server replication)

**F1.** In **Manage → Server replication**, wait until hotel-legacy-phys shows healthy replication and a recent **Last sync**. The first sync takes 30–90 minutes.

**F2.** Row menu **(…)** → **Test migration** → `vnet-lz-<prefix>` / **`snet-test-migration`**.

**F3.** From HV-HOST01 or another peered VM, open `http://<test-ip>/health`. It should return `OK (Xml)`.

**F4.** Row menu **(…)** → **Clean up test migration**. **Stop here** (recommended), or select **Migrate** and then **Complete migration** if you're replicating to a different landing zone.

📸 *Screenshot placeholder: Manage → Server replication – hotel-legacy-phys, replication healthy, test migration succeeded.*

### Manual Mobility install (only if push install fails)

1. On the replication appliance, find the Windows Mobility installer under `%ProgramData%\ASR\home\svsystems\pushinstallsvc\repository` (path per Learn; check it on your build). Copy it to `hotel-legacy-phys`.
2. In the Configuration Manager, generate the **Mobility service configuration file**, then copy it to `C:\Temp\config.json` on hotel-legacy-phys.
3. On hotel-legacy-phys, run PowerShell as Administrator in the installer folder:
   ```powershell
   .\UnifiedAgentInstaller.exe /Platform vmware /Silent /Role MS /CSType CSPrime /InstallLocation "C:\Program Files (x86)\Microsoft Azure Site Recovery"
   & "C:\Program Files (x86)\Microsoft Azure Site Recovery\agent\UnifiedAgentConfigurator.exe" /SourceConfigFilePath "C:\Temp\config.json" /CSType CSPrime
   ```
   `/Platform vmware` is correct for physical servers too.
## Expected result

Healthy agent-based replication and a successful test migration, showing the same Catalyst workflow customers use for physical/AWS/GCP servers.

## Cleanup / cost

- Disable replication, delete the replication appliance VM + its 620 GB disk, delete test/migrated VMs.
- Optionally redeploy the lab with `deployPhysicalServer=false` to save the B2ms cost.

## Learn

- [Migrate physical / other-cloud servers (agent-based)](https://learn.microsoft.com/azure/migrate/tutorial-migrate-physical-virtual-machines?view=migrate)
- [Replication appliance requirements](https://learn.microsoft.com/azure/migrate/migrate-replication-appliance)
- [Agent-based migration architecture](https://learn.microsoft.com/azure/migrate/agent-based-migration-architecture)

<!-- journey:footer -->

---

**✅ Done when:** replication is healthy and the test migration succeeded (cutover optional).

| Previous | | Next |
|:---|:---:|---:|
| ↩️ [Back to Wave 3](05b-execute-waves.md#wave-3) | 🗺️ [Journey](START-HERE.md) | [07 – SQL → SQL MI (Wave 2)](07-sql-to-sqlmi.md) ➡️ |
<!-- /journey:footer -->
