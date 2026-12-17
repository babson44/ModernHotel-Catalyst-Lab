# 07 – SQL Server 2016 → Azure SQL Managed Instance

<!-- journey:header -->
<sub>🗺️ [Journey](START-HERE.md) › [1 Prepare](00-prereqs.md) › [2 Deploy](01-deploy.md) › [3 Discover](02-discover-appliance.md) › [4 Assess](04-assess-business-case.md) › [5 Plan waves](05-wave-planning.md) › **6 Migrate** › [7 Code and AI](13-code-insights-modernize-cli.md)</sub>

| Stage | Needed for | Who | ⏳ Meanwhile you can |
|---|---|---|---|
| **6 Migrate** | 🟢 Deep dive for **Wave 2** · path B | 👤 You + Catalyst (DMS) | SQL MI takes 1–6 h to create: run Waves 0 and 1 meanwhile |
<!-- /journey:header -->

> **Goal:** move `HotelDb` from the out-of-support SQL Server 2016 on `hotel-sql` to **Azure SQL Managed Instance** (offline, backup/restore via Azure Database Migration Service), after comparing all SQL targets in Catalyst.
> **Time:** 45–60 min hands-on **+ 4–6 h** for the first SQL MI deployment (start it early!).
> **Product:** Azure Catalyst (formerly Azure Migrate).

## Feature status

| Capability | Status |
|---|---|
| Azure SQL assessment (MI, SQL DB incl. Hyperscale, SQL on Azure VM) | GA – verify Hyperscale appears as a recommended tier |
| DMS offline migration to SQL MI (Azure portal) | GA |
| Starting the SQL MI migration from a Catalyst wave | Verify in portal (fallback: start DMS directly – step D) |

## Lab values

| Item | Value |
|---|---|
| Source | `hotel-sql` 192.168.10.13, SQL Server **2016 SP2 Express**, instance `MSSQLSERVER`, DB `HotelDb` |
| App login | `hotel_app` – password in Key Vault `hotel-sql-app-password` |
| Consumers | hotel-web (.11) and hotel-svc (.12) via `hotel-sql.modernhotel.lab` |
| Target subnet | `vnet-lz-<prefix>` / `snet-sqlmi` 10.20.16.0/24 (delegated, NSG + route table ready) |
| End of support | SQL Server 2016 extended support ended **14 July 2026** |

## Steps

### A. Deploy the target (start first – takes hours)

**Easiest:** one command creates the SQL MI (you're its Entra admin), the backup storage account with container
`hoteldb-backups` and the Database Migration Service `dms-<prefix>`, plus the Wave 2 app targets:

```powershell
./scripts/Deploy-WaveTargets.ps1 -Wave 2 -ResourceGroup <your-lab-rg>
```

By hand (SQL MI + DMS only):

```bash
ME=$(az ad signed-in-user show --query id -o tsv); UPN=$(az ad signed-in-user show --query userPrincipalName -o tsv)
az deployment group create -g <rg> -f targets/sqlmi.bicep -p namePrefix=<prefix> entraAdminLogin=$UPN entraAdminObjectId=$ME --no-wait
az deployment group create -g <rg> -f targets/sql-migration.bicep -p namePrefix=<prefix>
```

Parameter names: see [targets/README.md](../targets/README.md). ⚠️ First MI in a subnet takes **~4–6 h**; General Purpose 4 vCores costs **hundreds of US$/month** – delete it after the demo.

### B. Compare targets in Catalyst

From [04 §D](04-assess-business-case.md#d-read-the-assessment) open the Azure SQL assessment (*Recommended*):

| Target | Pros for HotelDb | Cons |
|---|---|---|
| **SQL Managed Instance** ✅ chosen | Near 100 % compatibility, VNet-native, backup/restore migration | Deploy time, minimum cost |
| Azure SQL Database / **Hyperscale** | Serverless/Hyperscale scale, cheapest for small DB | Cross-DB/agent features differ |
| SQL Server on Azure VM | Full control, free ESUs (verify current terms) | You still patch the OS/SQL |

### C. Back up the source

1. From the host: `mstsc /v:192.168.10.13` → `labadmin`.
2. Elevated PowerShell on hotel-sql:
   ```powershell
   New-Item -ItemType Directory C:\Backups -Force | Out-Null
   sqlcmd -S localhost -E -Q "BACKUP DATABASE HotelDb TO DISK='C:\Backups\HotelDb.bak' WITH CHECKSUM, INIT"
   ```
3. Upload the backup to the container `hoteldb-backups` in the `st<prefix>bak…` storage account (created in A; or create your own storage account + container). Upload `HotelDb.bak` – e.g. copy `\\hotel-sql\C$\Backups\HotelDb.bak` to the host and use the portal **Storage browser → Upload** in Edge.

### D. Migrate (offline)

1. **Preferred:** **Execute → Waves** → `Wave2-CoreBooking` (or `Wave1-SQLMI` on the older 3-wave split) → **Configure parameters** → **Start execution**. Catalyst runs the SQL Server → SQL MI move as a **DMS offline** step. See [05b – Wave 2](05b-execute-waves.md#wave-2--core-booking-hotel-sql--sql-mi-hotel-svc--aks-hotel-web--app-service).
2. **Fallback:** Portal → **Azure Database Migration Service** → Create (Azure SQL migration) → **New migration** → source SQL Server, target Azure SQL Managed Instance, mode **Offline**, backup location **Azure Blob Storage** (`hoteldb-backups`), last backup file `HotelDb.bak`.
3. Target database name `HotelDb` → start. Status **Succeeded** in a few minutes.

### E. Recreate the login and fix the user

Connect to the MI (from the host via peering, SSMS or `sqlcmd -S <mi-fqdn> -U labadmin`):

```sql
CREATE LOGIN hotel_app WITH PASSWORD = '<value of hotel-sql-app-password>';
USE HotelDb;
ALTER USER hotel_app WITH LOGIN = hotel_app;   -- re-map orphaned user
```

### F. Repoint the apps

On **hotel-web** and **hotel-svc** (`mstsc /v:192.168.10.11` / `.12`), edit `Web.config` connection string `HotelDb`:

```xml
<add name="HotelDb" providerName="System.Data.SqlClient"
     connectionString="Data Source=<mi-name>.<dns-zone>.database.windows.net;Initial Catalog=HotelDb;User ID=hotel_app;Password=<secret>;Encrypt=True;" />
```

Then `iisreset`. Nested guests reach the MI through WinNAT → host → VNet peering; `AllowVnetInBound` on the MI NSG covers peered VNets.

Verify: `http://hotel-web.modernhotel.lab/health` → `OK`, reservations page lists the 20 seeded reservations.

📸 *Screenshot placeholder: DMS migration Succeeded + hotel-web reservations page served from SQL MI.*

## Expected result

`HotelDb` runs on SQL MI; legacy apps use it unchanged except the connection string; Catalyst shows the SQL instance as migrated.

## Cleanup / cost

Delete the SQL MI (`az sql mi delete`) and the DMS + storage account. Deleting the subnet's virtual cluster can take an extra hour.

## Learn

- [SQL Server → SQL MI migration overview](https://learn.microsoft.com/azure/azure-sql/migration-guides/managed-instance/sql-server-to-managed-instance-overview)
- [DMS: SQL Server → SQL MI offline (portal)](https://learn.microsoft.com/azure/dms/tutorial-sql-server-managed-instance-offline-ads)
- [Azure SQL assessment in Catalyst](https://learn.microsoft.com/azure/migrate/concepts-azure-sql-assessment-calculation)
- [SQL MI quickstart (deployment time)](https://learn.microsoft.com/azure/azure-sql/managed-instance/instance-create-quickstart)

<!-- journey:footer -->

---

**✅ Done when:** `HotelDb` is online on SQL MI and the hotel app reads from it.

| Previous | | Next |
|:---|:---:|---:|
| ↩️ [Back to Wave 2](05b-execute-waves.md#wave-2) | 🗺️ [Journey](START-HERE.md) | [08 – .NET → App Service (Wave 2)](08-dotnet-to-appservice-copilot.md) ➡️ |
<!-- /journey:footer -->
