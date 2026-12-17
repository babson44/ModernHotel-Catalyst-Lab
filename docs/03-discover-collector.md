# 03 – Offline discovery with the Azure Catalyst Collector

<!-- journey:header -->
<sub>🗺️ [Journey](START-HERE.md) › [1 Prepare](00-prereqs.md) › [2 Deploy](01-deploy.md) › **3 Discover** › [4 Assess](04-assess-business-case.md) › [5 Plan waves](05-wave-planning.md) › [6 Migrate](05b-execute-waves.md) › [7 Code and AI](13-code-insights-modernize-cli.md)</sub>

| Stage | Needed for | Who | ⏳ Meanwhile you can |
|---|---|---|---|
| **3 Discover** | 🟡 Optional · shows offline discovery | 👤 You | Runs alongside the appliance discovery in [02](02-discover-appliance.md) |
<!-- /journey:header -->

> **Goal:** show the *offline* discovery path – the Collector inventories servers without a live connection to Azure, exports a ZIP, and you import it into a **new** Catalyst project.
> **Time:** 30 min hands-on + ~45 min processing after import.
> **Product:** Azure Catalyst (formerly Azure Migrate).

## Feature status

| Capability | Status |
|---|---|
| Collector (offline discovery, export/import ZIP) | Verify in portal (GA/Preview label shown on the *Using collector* option) |

## When to use it

Customers who can't (yet) allow an appliance to talk to Azure: the Collector runs fully offline, you carry the ZIP out. It treats every server as **physical** (Windows admin / Linux root-capable credentials).

## Prerequisites

| Requirement (Learn) | Lab |
|---|---|
| Windows Server 2019/2022/2025 + IIS | Host `HV-HOST01` is WS2022 – `Install-Collector.ps1` enables IIS |
| 8 vCPU, 16 GB RAM, 80 GB free | Host has 16 vCPU / 128 GB |
| Collector package (~936 MB) | Pre-downloaded by bootstrap to `C:\Lab\tools` from https://aka.ms/Migrate/DownloadCollector |
| Credentials | Windows: `labadmin`; Linux: `labadmin` (sudo) |

> The Collector is installed **on the host** for convenience. In a real engagement use a dedicated server.

## Steps

### A. Install

1. Bastion into `vm-<prefix>-hv` as `labadmin`.
2. Elevated PowerShell, from the lab scripts folder (see `C:\Lab\LAB-STATUS.md`):
   ```powershell
   .\Install-Collector.ps1
   ```
   The script extracts the package and runs `.\AzureMigrateCollector.ps1`; choose the **fresh install** option when prompted.
3. Open the Collector web UI (shortcut/URL printed by the installer – verify).

### B. Discover

1. Add credentials:
   - Windows: `labadmin` / lab password
   - Linux: `labadmin` / lab password
2. Add servers by IP or FQDN:
   ```text
   192.168.10.11, 192.168.10.12, 192.168.10.13, 192.168.10.14, 192.168.10.15, 192.168.10.16
   ```
   Optionally add `10.10.2.4` (`hotel-legacy-phys`).
3. Validate → **Start discovery**. Let it collect for at least 30–60 min (longer = better performance data).

### C. Export

1. **Export** in the Collector UI.
2. The ZIP is written under `C:\ProgramData\Microsoft Azure\OfflineData\`.
3. Copy it to your workstation (Bastion native client file transfer, or upload to a storage account with `az storage blob upload`).

### D. Import into a **new** project

> Import only works into a **new** project – do not use `migr-<prefix>` if the appliance already registered there.

1. Portal → Azure Catalyst → **Create project** `migr-<prefix>-offline` in your lab RG, same geography.
2. **Discover** → **Using collector** (label may differ – verify in portal) → upload the ZIP.
3. Wait **~45 min** before creating assessments.

## Expected result

The offline project lists the six guests (as physical servers) with performance data; you can build an Azure VM assessment exactly as in [04](04-assess-business-case.md).

📸 *Screenshot placeholder: offline project showing 6 discovered servers, source "Collector".*

## Compare with the appliance

| | Appliance ([02](02-discover-appliance.md)) | Collector |
|---|---|---|
| Connectivity | Continuous to Azure | Offline, ZIP import |
| Server type | Hyper-V VMs (via host) | Physical |
| Dependency map, SQL/web app depth | Full | Verify coverage in Learn |
| Project | Existing | New project only |

## Cleanup

Delete the extra project when done. Remove IIS from the host if you want: `Uninstall-WindowsFeature Web-Server` (not required).

## Learn

- *Discover servers using the Azure Catalyst Collector* – [search Learn](https://learn.microsoft.com/search/?terms=Azure%20Catalyst%20collector%20offline%20discovery)
- [Physical server discovery requirements](https://learn.microsoft.com/azure/migrate/migrate-support-matrix-physical)

<!-- journey:footer -->

---

**✅ Done when:** the Collector ZIP is imported into a **second** Catalyst project and its servers show up.

| Previous | | Next |
|:---|:---:|---:|
| ⬅️ [02 – Discover with the appliance](02-discover-appliance.md) | 🗺️ [Journey](START-HERE.md) | [03b – Import (optional)](03b-discover-import.md) ➡️ |
<!-- /journey:footer -->
