# Grand Azure Hotel Group – estate context for Azure Catalyst import

> **Fictional data.** This context file goes with `cmdb-servicenow-export.csv` (and optionally the
> RVTools CSVs/XLSX) for the **AI-mapped "Inventory exports" import (preview)** in Azure Catalyst
> (formerly Azure Migrate). Upload it as the optional context file, or zip it with the export
> (`Build-RVToolsXlsx.ps1 -BundleAiImport`). The AI mapping uses this file to understand our custom
> columns, units, matching rules and exclusions. The business context below also helps when you
> review the result with Copilot and later build the business case and wave plan.

## 1. Business context

- **Company:** Grand Azure Hotel Group. One flagship property (Grand Azure Hotel, Boston), 6 smaller
  partner hotels that use the central booking and loyalty platforms.
- **Data center:** a single co-located data center, *Boston DC1*. The co-location contract **ends on
  30 June 2027**, and the board has approved a **data center exit** by then. Nothing new may be purchased
  for DC1 hardware.
- **Virtualization:** VMware vSphere 6.7 (vCenter `vcsa01.grandazure.local`, out of general support)
  for production and management; vSphere 7.0 for the PCI cluster. VMware renewal costs went up
  significantly; avoiding the renewal is part of the business case.
- **Scope:** 30 virtual servers in VMware, 1 retired CMDB record.

## 2. Applications and dependencies

| Application | Servers | Notes |
|---|---|---|
| Online Booking (hotel-web) | gah-web01, gah-web02 | ASP.NET MVC on IIS behind a hardware load balancer. Calls the Reservation Service and HotelDb. Revenue-critical. |
| Group Booking Portal | gah-web03 | Old ASP.NET 4.5 Web Forms app, Windows Server 2012 R2. Low use – candidate to retire or rehost. |
| Reservation Service (hotel-svc) | gah-wcf01, gah-wcf02 | WCF (SOAP + REST) on IIS. Used by hotel-web, loyalty, the integration gateway and PMS interfaces. |
| HotelDb | gah-sql01, gah-sql02 | SQL Server 2016 Enterprise, Always On availability group (listener `gah-sqlag`). Second NIC on VLAN25 is the cluster heartbeat. Uses SQL Agent jobs, linked server to gah-pms01. |
| SSRS Reporting | gah-sqlrpt01 | SQL Server 2016 Reporting Services; reads HotelDb. |
| Loyalty (Tomcat/Java) | gah-java01, gah-java02 | Spring Boot WAR on Tomcat 9 / Java 8. Calls the Reservation Service. |
| Loyalty DB | gah-pg01 (primary), gah-pg02 (replica) | PostgreSQL 14 streaming replication. |
| Property Management System (PMS) | gah-pms01, gah-pms02 | Vendor application with SQL Express; vendor support for this version ends 2026. gah-pms02 hosts interfaces (channel manager, key-card bridge). |
| Restaurant POS | gah-pos01, gah-pos02 | **PCI DSS scope.** Isolated VLAN40 and dedicated cluster CL-PCI. |
| Door Key-Card System | gah-keys01 | Needs a **USB license dongle** passed through from the ESXi host. |
| Messaging | gah-mq01 | RabbitMQ – PMS and POS events. |
| Integration Gateway | gah-api01 | nginx reverse proxy for OTA and partner APIs. |
| BI | gah-rpt01 | Power BI Report Server. |
| Shared infrastructure | gah-dc01/02 (AD DS, DNS), gah-fs01/02 (file shares), gah-prt01 (print), gah-bkp01 (backup), gah-wsus01, gah-mon01 (Zabbix), gah-jump01 | |
| Development | gah-dev01 | Powered off since 2024. |

Main dependency chain: **hotel-web → hotel-svc → HotelDb**; **loyalty → hotel-svc** and **loyalty → Loyalty DB**;
**PMS ↔ HotelDb** (linked server) and **PMS → RabbitMQ → POS**.

## 3. Constraints

- **PCI DSS:** gah-pos01 and gah-pos02 are in PCI scope. They must stay in a separate, segmented network
  in Azure (separate subnet/VNet, NSGs, no shared jump box), and must move in their own wave after a QSA
  review. Do not group them with other servers.
- **Change freeze:** no production changes **15 June – 15 September** (summer peak season) and
  **15 December – 5 January**. Migration cut-overs must be scheduled outside these windows.
- **Downtime:** Online Booking and the Reservation Service: maximum 30 minutes, at night (01:00–04:00 ET).
  Other applications: 4 hours at a weekend.
- **End of support:** Windows Server 2012 R2 (gah-web03, gah-fs01, gah-prt01, gah-pms01, gah-keys01),
  SQL Server 2016, RHEL 7 (gah-mon01, gah-mq01) and Ubuntu 18.04 (gah-java02, gah-dev01) are past or close
  to end of standard support – include Extended Security Updates and upgrade options in the business case.
- **Licensing:** Windows Server and SQL Server licenses have Software Assurance – use **Azure Hybrid Benefit**.
- **Identity:** applications use Windows authentication to SQL Server today; the target state uses
  Microsoft Entra ID and managed identities.

## 4. Target preferences

- **Modernize first (PaaS):** hotel-web → Azure App Service; hotel-svc → AKS (Windows node pool or after
  CoreWCF port); loyalty → Azure Container Apps; HotelDb → Azure SQL Managed Instance; Loyalty DB →
  Azure Database for PostgreSQL – Flexible Server; file shares → Azure Files; SSRS → Power BI.
- **Rehost (Azure VMs)** where PaaS isn't possible yet: PMS, POS (PCI landing zone), key-card system
  (needs a USB-over-IP solution), RabbitMQ.
- **Retire:** gah-dev01, gah-wsus01 (replaced by Azure Update Manager), gah-mon01 (replaced by Azure Monitor),
  gah-bkp01 (replaced by Azure Backup), gah-jump01 (replaced by Azure Bastion). gah-prt01 → Universal Print.
- **Region:** East US 2 (primary), Central US (DR). Pay-as-you-go pricing for the business case, with
  3-year reservations as a comparison.

## 5. Instructions for the AI-mapped import

**Files**

| File | Content | Key column |
|---|---|---|
| `cmdb-servicenow-export.csv` | ServiceNow `cmdb_ci_server` export | `name` (short host name, lower case), `fqdn` |
| `rvtools-*.csv` / `RVTools_export_all.xlsx` (optional) | VMware inventory | `VM` (upper case, e.g. `GAH-WEB01`), `DNS Name` |

**Column meanings and units (CMDB)**

- `name` = server name. `fqdn` = fully qualified name. `ip_address` = primary IPv4 address.
- `os` + `os_version` = operating system and version (e.g. "Windows 2016 Standard", "10.0.14393";
  "Linux Red Hat", "8.9"; "Linux Ubuntu", "22.04").
- `cpu_count` = number of **vCPUs (cores)**.
- `ram` = memory in **MB**.
- `disk_space` = total provisioned disk in **GB**.
- `u_application`, `u_business_owner`, `u_environment`, `u_support_group` = custom fields; keep them as
  tags/metadata (application, owner, environment, support group). Use `u_application` to group servers
  into applications.
- `install_status`: `1` = Installed (in scope), `7` = Retired.
- `sys_class_name`: `cmdb_ci_win_server` = Windows, `cmdb_ci_linux_server` = Linux.
- All servers are **virtual machines on VMware**.

**Matching across files**

- Match the CMDB `name` to the RVTools `VM` column **case-insensitively** (`gah-web01` = `GAH-WEB01`),
  or match `fqdn` to the RVTools `DNS Name`.

**Precedence**

- For hardware (CPU, memory, disks, power state) the **RVTools data wins** – the CMDB is updated manually
  and can be out of date (for example, the CMDB still shows 4096 MB for gah-web03; VMware shows 8192 MB).
- For business data (application, owner, environment, support group) the **CMDB wins**.

**Exclusions**

- Exclude records with `install_status` = `7` (retired), e.g. **gah-fax01**.
- Keep gah-dev01 in the inventory (environment Development, powered off) so that it shows up as a
  retirement candidate.
