# 03b – Import discovery (CSV, RVTools, CMDB) (Preview)

<!-- journey:header -->
<sub>🗺️ [Journey](START-HERE.md) › [1 Prepare](00-prereqs.md) › [2 Deploy](01-deploy.md) › **3 Discover** › [4 Assess](04-assess-business-case.md) › [5 Plan waves](05-wave-planning.md) › [6 Migrate](05b-execute-waves.md) › [7 Code and AI](13-code-insights-modernize-cli.md)</sub>

| Stage | Needed for | Who | ⏳ Meanwhile you can |
|---|---|---|---|
| **3 Discover** | 🟡 Optional · shows VMware / CMDB import | 👤 You | Can run **during the bootstrap**: it only needs the Catalyst project |
<!-- /journey:header -->

> **Goal:** simulate a VMware / CMDB-sourced estate **without VMware** by importing sample files – Catalyst template CSV, RVTools XLSX and an AI-mapped ServiceNow export with a context file.
> **Time:** 20–30 min.
> **Product:** Azure Catalyst (formerly Azure Migrate).

## Feature status

| Capability | Status |
|---|---|
| Import via Catalyst CSV template | GA (long-standing) – verify |
| RVTools XLSX import | Preview |
| AI-mapped import (.csv/.xlsx/.json + context file) | **Preview** |

## Sample files (`samples/import/`)

| File | Use |
|---|---|
| `AzureCatalyst-import-template.csv` | Grand Azure Hotel servers in the Catalyst CSV template format |
| `rvtools-*.csv` + `Build-RVToolsXlsx.ps1` | RVTools tabs (vInfo, vCPU, vMemory, vDisk, vNetwork…) → build an `.xlsx` |
| `cmdb-servicenow-export.csv` | ServiceNow CMDB export (non-standard columns) for AI mapping |
| `estate-context.md` | Context file (business owners, criticality, migration constraints) |

Limits: ZIP up to **500 MB**; context file `.md/.txt/.pdf/.docx`.

## Prerequisites

- A Catalyst project (use a separate project such as `migr-<prefix>-import` to keep demo data clean).
- PowerShell 7 with the `ImportExcel` module for the RVTools builder (`Install-Module ImportExcel -Scope CurrentUser`) – verify the script header.

## Steps

### A. Template CSV

1. Portal → Azure Catalyst → project → **Discover** → **Import** (verify label) → choose **Azure Catalyst CSV**.
2. Upload `samples/import/AzureCatalyst-import-template.csv`.
3. Wait for import status **Completed**; check **Discover → All inventory**.

### B. RVTools

1. Build the workbook:
   ```powershell
   cd samples/import
   ./Build-RVToolsXlsx.ps1          # produces rvtools-grand-azure-hotel.xlsx (name per script output)
   ```
2. **Import** → **RVTools (XLSX)** → upload the workbook.
3. The servers appear as VMware VMs – ideal to show VMware-style assessments without vCenter.

### C. AI-mapped import (CMDB)

1. **Import** → *other format / AI-assisted mapping* (verify label).
2. Upload `cmdb-servicenow-export.csv` and the optional context file `estate-context.md`.
3. Review the **proposed column mapping** (e.g. `u_hostname` → server name, `cpu_count` → cores, `ram_mb` → memory). Correct anything wrong, then confirm.
4. Wait for completion.

📸 *Screenshot placeholder: AI column-mapping review page with confidence scores.*

## Expected result

Imported servers show in inventory with OS, cores, memory, disks; you can create **Azure VM assessments** and a **business case** from them ([04](04-assess-business-case.md)). Imported data has **no** performance history or dependencies unless included in the file – assessments use *as-on-premises* sizing.

## Talking points

- Import is the fastest way to a first business case (hours, not weeks).
- AI mapping removes the "reformat the CMDB export" step; the context file lets Catalyst consider business info.
- Replace imported data later with appliance discovery for performance-based sizing.

## Cleanup

Delete the import project when done – no cost.

## Learn

- [Import servers using a CSV file](https://learn.microsoft.com/azure/migrate/tutorial-discover-import)
- *Import discovery – RVTools and AI-assisted mapping (preview)* – [search Learn](https://learn.microsoft.com/search/?terms=Azure%20Catalyst%20import%20RVTools)

<!-- journey:footer -->

---

**✅ Done when:** the imported sample servers appear in the import project.

| Previous | | Next |
|:---|:---:|---:|
| ⬅️ [03 – Collector](03-discover-collector.md) | 🗺️ [Journey](START-HERE.md) | [04 – Assess](04-assess-business-case.md) ➡️ |
<!-- /journey:footer -->
