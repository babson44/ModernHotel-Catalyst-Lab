# 02 – Discover with the Hyper-V appliance

> **Goal:** register the pre-imported Azure Catalyst appliance, point it at the Hyper-V host, and run agentless discovery: inventory, software inventory, SQL Server, web apps (IIS/Tomcat), PostgreSQL and dependency analysis.
> **Time:** 30–45 min hands-on + 1–24 h for discovery data to fill in (servers appear in ~15 min; software inventory/SQL/web apps within a few hours; dependency data grows over time).
> **Product:** Azure Catalyst (formerly Azure Migrate).

| ← Prev | [01 – Deploy](01-deploy.md) | Next → | [03 – Collector](03-discover-collector.md) / [04 – Assess](04-assess-business-case.md) |
|---|---|---|---|

## Feature status

| Capability | Status |
|---|---|
| Hyper-V appliance discovery, software inventory, agentless dependency analysis | GA |
| SQL Server + ASP.NET/IIS + Java/Tomcat web app discovery | GA |
| PostgreSQL discovery/assessment | Preview |

## Prerequisites

- [01](01-deploy.md) finished – `LAB-STATUS.md` shows the `Appliance` phase ✅.
- Catalyst project `migr-<prefix>` (or a new project in your RG) and **Azure Migrate Owner** / Contributor on it.
- You can register Entra apps ([00](00-prereqs.md#1-azure-subscription--tenant)).
- Password: Key Vault secret `lab-admin-password` (same for `labadmin` everywhere).

## Lab values

| Item | Value |
|---|---|
| Appliance VM (on host) | `azmigrate-appliance`, IP **192.168.10.20** (DHCP reservation) |
| Appliance config manager | `https://192.168.10.20:44368` |
| Hyper-V host (discovery source) | **192.168.10.1** (`HV-HOST01`), WinRM 5985/5986 |
| Windows guests | hotel-web .11, hotel-svc .12, hotel-sql .13, hotel-files .16 – WinRM 5985 |
| Linux guests | hotel-java .14, hotel-pg .15 – SSH 22, `labadmin` has sudo NOPASSWD |

Appliance spec (Learn): 8 vCPU, 16 GB RAM (lab gives 32 GB), 80 GB disk, WS2022 eval VHD (licence 180 days).

## Steps

### A. Generate the project key (Azure portal)

1. Portal → **Azure Catalyst** → open project `migr-<prefix>`.
2. **Discover** (servers, databases and web apps) → *Are your servers virtualized?* **Yes, with Hyper-V** (labels may differ – verify in portal).
3. Name the appliance `mhcathvapp` (the portal allows **3–14 characters**) → **Generate key** (creates the Hyper-V site, Key Vault and Entra app in the project RG; ~2–5 min). Copy the **project key**.
   - Spinning for more than 10 minutes? Your project is missing its server *solutions* (labs deployed before v0.1.6). Fix: [99 – Generate key spins forever](99-troubleshooting.md#generate-key-spins-forever).
4. Skip the VHD download – the lab already imported it.

### B. Finish the appliance OOBE

1. Bastion into `vm-<prefix>-hv` as `labadmin`.
2. Open **Hyper-V Manager** → `azmigrate-appliance` → **Connect**.
3. Accept the licence terms and set the local **Administrator** password (use the lab password to keep it simple). Sign in.
4. The config manager opens automatically in Edge on the appliance. You can also use it from the host: `https://192.168.10.20:44368` (accept the self-signed certificate).

### C. Register the appliance

1. **Set up prerequisites**: accept terms; wait for connectivity, time-sync and auto-update checks to pass (the appliance updates itself – may restart the page).
2. Paste the **project key** → **Verify**.
3. **Login** → a device code appears → open `https://microsoft.com/devicelogin` (on the appliance or your laptop) → sign in with your Azure account.
4. Wait for *Appliance has been successfully registered*.

### D. Add the Hyper-V host

1. **Step 1: Provide Hyper-V host credentials** → **Add credentials**: friendly name `hv-host`, user `HV-HOST01\labadmin` (or `labadmin`), password = lab password.
2. **Step 2: Provide Hyper-V host/cluster details** → **Add discovery source** → **Add single item** → IP **`192.168.10.1`**, credentials `hv-host`.
3. Validation should show **Validated**. If not, see [99 – appliance can't reach host](99-troubleshooting.md#appliance-cant-reach-the-hyper-v-host).

### E. Add guest credentials (software inventory, SQL, web apps, dependencies)

1. **Step 3: Provide server credentials** → keep *Guest discovery* / *dependency analysis* toggles **On**.
2. **Add credentials**:

| Friendly name | Type | User | Notes |
|---|---|---|---|
| `win-guests` | Windows (non-domain) | `labadmin` | hotel-web, hotel-svc, hotel-sql, hotel-files |
| `linux-guests` | Linux (non-domain) | `labadmin` | hotel-java, hotel-pg (sudo NOPASSWD configured) |
| `sql-auth` *(optional)* | SQL Server authentication | dedicated discovery login | Only if Windows auth to SQL fails – `sa` is disabled; `hotel_app` lacks server-level permissions. Create a least-privilege login using the script on Learn. |
| `pg-auth` *(preview, if offered)* | PostgreSQL | a role with `pg_read_all_settings`/`pg_monitor` | For PostgreSQL discovery – verify credential type in the appliance |

3. **Start discovery**.

### F. Verify in the portal

1. After ~15 min: project → **Servers, databases and web apps** → *Discovered servers* = **6** (hotel-web, hotel-svc, hotel-sql, hotel-java, hotel-pg, hotel-files; the appliance itself may also appear).
2. Within a few hours: **Software inventory**, **SQL Server instances** (`hotel-sql\MSSQLSERVER`, 2016 SP2 Express, DB `HotelDb`), **Web apps** (IIS: hotel-web, hotel-svc; Tomcat: `loyalty`), PostgreSQL 14 (preview).
3. **Dependency analysis (agentless)**: open hotel-web → **Dependencies** → view the map. Expected edges: hotel-web → hotel-sql:1433, hotel-web → hotel-svc:80, hotel-svc → hotel-sql:1433, hotel-java → hotel-pg:5432.

📸 *Screenshot placeholder: dependency map showing hotel-web connected to hotel-sql (1433) and hotel-svc (80).*

> Tip: generate traffic so dependencies show up – browse `http://hotel-web.modernhotel.lab/` and `http://hotel-java.modernhotel.lab:8080/loyalty/` from the host a few times.

## Expected result

All six guests discovered with OS **Windows Server 2016** / **Ubuntu 22.04**, SQL Server **2016**, IIS and Tomcat web apps, and a dependency map – ready for [04 – Assess](04-assess-business-case.md).

## Cleanup / cost

No Azure cost for discovery. Keep the appliance running while you want continuous data. Appliance eval licence expires after 180 days.

## Learn

- [Discover servers on Hyper-V with Azure Catalyst](https://learn.microsoft.com/azure/migrate/tutorial-discover-hyper-v)
- [Set up an appliance for Hyper-V](https://learn.microsoft.com/azure/migrate/how-to-set-up-appliance-hyper-v)
- [Appliance requirements](https://learn.microsoft.com/azure/migrate/migrate-appliance) – ports 44368, WinRM 5985/5986, SSH 22
- [Discover software inventory, SQL and web apps](https://learn.microsoft.com/azure/migrate/how-to-discover-applications)
- [Dependency analysis](https://learn.microsoft.com/azure/migrate/concepts-dependency-visualization)
- Appliance VHD (Hyper-V): https://go.microsoft.com/fwlink/?linkid=2191848 · script installer: https://go.microsoft.com/fwlink/?linkid=2191847
