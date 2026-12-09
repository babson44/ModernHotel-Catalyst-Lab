# Sample import files – Grand Azure Hotel Group VMware estate

> **All data in this folder is fictional.** Server names, IP addresses, UUIDs, people and numbers were
> made up for the lab. They describe a ~30-server VMware estate that looks like the "real" hotel
> applications you deploy in the lab (booking website, WCF reservation service, SQL Server, Tomcat
> loyalty service, PostgreSQL, file servers), plus the typical rest of a hotel data center
> (AD, PMS, PCI POS, print, backup, monitoring, ...).

Use these files with **Azure Catalyst (formerly Azure Migrate)** to try every *import* discovery path
without access to a real VMware environment. The step-by-step lab is in
[docs/03b-discover-import.md](../../docs/03b-discover-import.md).

## Files and import paths

| File | Import path in Azure Catalyst | Notes |
|---|---|---|
| `AzureCatalyst-import-template.csv` | **Start discovery → Using custom import → CSV** (Azure Catalyst CSV template) | 30 servers in the import template format, incl. utilization and per-disk IOPS/throughput, so performance-based assessments work. |
| `rvtools-vInfo.csv`, `rvtools-vHost.csv`, `rvtools-vDatastore.csv`, `rvtools-vSnapshot.csv`, `rvtools-vPartition.csv`, `rvtools-vMemory.csv`, `rvtools-vDisk.csv`, `rvtools-vNetwork.csv`, `rvtools-vUSB.csv`, `rvtools-dvPort.csv` | Source for the RVTools workbook | CSV versions of the RVTools tabs, with RVTools column names. |
| `Build-RVToolsXlsx.ps1` | Builds `RVTools_export_all.xlsx` for **Start discovery → Using custom import → VMware inventory (RVTools XLSX)** (preview) | Azure Catalyst needs the **XLSX** (one worksheet per tab); a Git repo can't ship a generated workbook, so build it locally. |
| `cmdb-servicenow-export.csv` | **Start discovery → Using file import → Inventory exports from ServiceNow, Dynatrace, Ansible, etc.** (AI-mapped import, preview) | ServiceNow `cmdb_ci_server`-style export with custom `u_*` columns; 31 records, 1 retired. |
| `estate-context.md` | Optional **context file** for the AI-mapped import | Explains columns, units, cross-file matching, precedence and exclusions, plus business context (PCI, change freeze, DC exit). |

## 1. CSV template import

1. Azure Catalyst project → **Start discovery → Using custom import** → file type **CSV**.
2. Upload `AzureCatalyst-import-template.csv` and wait for the import to finish (check the import
   status/errors file if rows are rejected).
3. Create an assessment (performance-based works because utilization and disk counters are included).

Mandatory columns are **Server name, Cores, Memory (In MB), OS name**; everything else is optional.
The template supports up to 20 disks per server (we use up to 4) and up to 20,000 servers per file.

> **About the headers:** The column list comes from the Microsoft Learn article *Discover servers by
> importing CSV*. These details were **not verified** against the downloadable template and are based on
> earlier versions of it: the `*` prefix that marks mandatory columns, the plural header "IP addresses",
> and the trailing "Virtual machine manager ID" and "MAC Address" columns (filled with the VMware VM UUID
> and primary MAC). If the import complains about headers, download the current template from the
> portal (**Download template**) and paste our rows under its headers – the column *order* in our file
> follows the template.

Imported servers are for assessment and business case only – they can't be replicated or migrated.

## 2. RVTools XLSX import (preview)

```powershell
Install-Module ImportExcel -Scope CurrentUser   # once; no Excel needed
./samples/import/Build-RVToolsXlsx.ps1          # -> samples/import/RVTools_export_all.xlsx
```

Then **Start discovery → Using custom import →** file type **VMware inventory (RVTools XLSX)** and upload
`RVTools_export_all.xlsx`.

- Required worksheets: **vInfo, vHost, vDatastore, vSnapshot, vPartition, vMemory** (all included).
  vDisk, vNetwork, vUSB, dvPort and vCD (derived from vInfo by the script) are added too.
- Keep the workbook's sensitivity label at **General** (or none) – encrypted/labelled files can't be read.
- The import shows one disk per server with the total storage from the file.
- Column names follow real RVTools exports (`# CPU`, `# NICs`, `In Use MiB`); the Learn article writes
  a few of them slightly differently (for example `#CPU`). If an import fails, compare the headers with
  the current article.
- Microsoft doesn't produce or support RVTools. Note the RVTools website supply-chain incident of
  May 2025 – in a real project, download RVTools only from the verified vendor site and check the hash.

## 3. AI-mapped import of inventory exports (preview)

1. **Start discovery → Using file import →** *Inventory exports from ServiceNow, Dynatrace, Ansible, etc.*
2. Upload `cmdb-servicenow-export.csv` (optionally also the RVTools XLSX) and `estate-context.md` as the
   context file – or upload the ZIP created by `./Build-RVToolsXlsx.ps1 -BundleAiImport`
   (`GrandAzure-inventory-export.zip`). Each upload can be up to 500 MB; .csv, .xlsx and .json are accepted,
   context files can be .md, .txt, .pdf or .docx.
3. Review the result: download the review package (all-inventory CSV + `import-logic.txt`) or review it
   with Copilot. Check that **gah-fax01 was excluded** (retired), that memory for gah-web03 is **8192 MB**
   (RVTools wins over the stale CMDB) and that `u_application` became application/tag data.
4. **Save to inventory.** Saved data can't be edited – re-import if you need to change something.

## Estate at a glance

| Group | Servers | OS |
|---|---|---|
| Web / booking | GAH-WEB01–03, GAH-API01 | WS2016, WS2012 R2, Ubuntu 22.04 |
| WCF reservations | GAH-WCF01–02 | WS2016 |
| SQL Server 2016 | GAH-SQL01–02 (AG), GAH-SQLRPT01 | WS2016 |
| Java loyalty | GAH-JAVA01–02 | Ubuntu 22.04 / 18.04 |
| PostgreSQL | GAH-PG01–02 | RHEL 8 |
| Files / print | GAH-FS01–02, GAH-PRT01 | WS2012 R2, WS2019 |
| Identity | GAH-DC01–02 | WS2019, WS2016 |
| Hotel systems | GAH-PMS01–02, GAH-KEYS01, GAH-MQ01 | WS2012 R2, WS2016, RHEL 7 |
| PCI POS | GAH-POS01–02 | WS2016 |
| Ops / mgmt | GAH-BKP01, GAH-JUMP01, GAH-MON01, GAH-WSUS01, GAH-RPT01 | WS2019, WS2016, RHEL 7 |
| Dev | GAH-DEV01 (powered off) | Ubuntu 18.04 |

vCenter `vcsa01.grandazure.local`, datacenter `GAH-Boston-DC`, clusters `CL-PROD-01`, `CL-PROD-02`,
`CL-MGMT`, `CL-PCI` (10 ESXi hosts), networks `10.50.x.0/24` on VLANs 10/20/25/30/40/50.
