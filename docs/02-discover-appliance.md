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

The **project key** is a long one-time code. You paste it into the appliance in step C, and it tells the appliance which Catalyst project to report to. You do all of step A from the Azure portal on your laptop. Nothing here happens on the VMs yet.

**A1. Open the project**

1. Go to [portal.azure.com](https://portal.azure.com). In the top search bar, type **Azure Catalyst** and open it.
2. In the left menu, select **All projects** (or **Projects**). Then select **`migr-<prefix>`** (for example `migr-mhcat`) in your lab resource group.

**A2. Start the Discover wizard**

1. In the project, find the **discover** entry point, which depends on the portal version:
   - Catalyst portal: project **Overview** → the *Discover* card → **Discover** (or **Manage → Appliances** → add appliance).
   - Classic view: **Servers, databases and web apps** → **Discovery and assessment** → **Discover**.
2. For *Are your servers virtualized?*, choose **Yes, with Hyper-V**.

> Labels sometimes move between portal releases. You're looking for the page whose first box is **1: Generate project key**.

**A3. Name the appliance**

In **1: Generate project key → Name your appliance**, type **`mhcathvapp`**.

| Rule | Why |
|---|---|
| Letters and numbers only, **3–14 characters**, no hyphens or spaces | The portal rejects anything else (*"must be between 3-14 characters"*) |
| Use a new name each time you retry | A failed attempt can leave the old name half-created |

**A4. Click Generate key and wait (2–5 min)**

1. Select **Generate key**.
2. **Keep this browser tab open** until it finishes. Closing it stops the setup.

While it spins, Azure creates these resources **for you** in your lab resource group. You don't create any of them yourself:

| Created automatically | Example name in the lab | What it's for |
|---|---|---|
| Hyper-V site (`Microsoft.OffAzure/HyperVSites`) | `mhcathvapp####site` | Azure's "folder" for this appliance. Every server it finds is stored here. |
| Master site (`Microsoft.OffAzure/MasterSites`) | `migr-mhcat…mastersite` | Groups all sites (Hyper-V, physical, etc.) of the project. |
| Assessment project (`Microsoft.Migrate/assessmentProjects`) | `mhcathvapp####project` | Holds the assessments and business case you build in [04](04-assess-business-case.md). |
| Key Vault | `migr-mhcat####kv` | Stores the appliance's certificates securely. **Not** the same as the lab's own vault `kv-mhcat-…` with the lab password. |

`####` is a random number the portal adds.

> Spinning for more than 10 minutes and no new resources in the resource group? Your project is missing its server *solutions* (labs deployed before v0.1.6). Fix: [99 – Generate key spins forever](99-troubleshooting.md#generate-key-spins-forever).

**A5. Copy and save the key**

1. When it's done, a green tick appears and a **Project key** box shows a long string.
2. Select the **copy icon** next to the key.
3. Paste it into Notepad on your laptop and keep it until step C2.

> Lost it? Come back to the same Discover page. The key for an existing appliance name is shown again, or you can generate a new one with a new name.

**A6. Skip "2: Download Azure Catalyst appliance"**

The lab already downloaded and imported the appliance VHD as the VM `azmigrate-appliance` on the Hyper-V host, so don't download it again.

**A7. (Optional) Check it worked**

In the portal, open your lab resource group → **Overview** and select **Show hidden types**. You should see the four new resources from A4. Or run this in Cloud Shell:

```bash
az resource list -g <your-rg> --query "[?contains(type,'OffAzure') || contains(type,'assessmentProjects')].{name:name,type:type}" -o table
```

### B. Finish the appliance OOBE

1. Bastion into `vm-<prefix>-hv` as `labadmin`.
2. Open **Hyper-V Manager** → `azmigrate-appliance` → **Connect**.
3. Accept the licence terms and set the local **Administrator** password (use the lab password to keep it simple). Sign in.
4. The config manager opens automatically in Edge on the appliance. You can also use it from the host: `https://192.168.10.20:44368` (accept the self-signed certificate). When Windows asks you to *Sign in to access this site*, enter the **appliance's** local account, not `labadmin`: user `<appliance-computer-name>\Administrator` (for example `WIN-HE83BBJQC69\Administrator`, or `192.168.10.20\Administrator`), plus the password you set in step 3.

### C. Register the appliance

1. **Set up prerequisites**: accept terms; wait for connectivity, time-sync and auto-update checks to pass (the appliance updates itself – may restart the page).
2. Paste the **project key** → **Verify**.
3. **Login** → a device code appears → open `https://microsoft.com/devicelogin` (on the appliance or your laptop) → sign in with your Azure account.
4. Wait for *Appliance has been successfully registered*.

### D. Add the Hyper-V host

> **Friendly names: letters and numbers only.** No hyphens, spaces or underscores. The appliance rejects `hv-host` with *"Friendly name must include only digits and alphabets"*, so use the names below exactly.

1. **Step 1: Provide Hyper-V host credentials** → **Add credentials**: Source type **Hyper-V Host/Cluster**, friendly name **`hvhost`**, user `labadmin` (or `HV-HOST01\labadmin`), password = **the lab password** (the same one you use everywhere) → **Save**.
2. **Step 2: Provide Hyper-V host/cluster details** → **Add discovery source** → **Add single item** → IP **`192.168.10.1`**, credentials **`hvhost`**.
3. Validation should show **Validated**. If not, see [99 – appliance can't reach host](99-troubleshooting.md#appliance-cant-reach-the-hyper-v-host).

### E. Add guest credentials (software inventory, SQL, web apps, dependencies)

1. **Step 3: Provide server credentials** → keep *Guest discovery* / *dependency analysis* toggles **On**.
2. **Add credentials**:

| Friendly name | Credentials type | Username | Password | Add it? |
|---|---|---|---|---|
| `winguests` | Windows (Non-domain) | `labadmin` | **the lab password**, the same one you use for Bastion and the host | ✅ **Yes**. It covers hotel-web, hotel-svc, hotel-sql and hotel-files. It also covers **SQL Server** discovery: `labadmin` is a local admin, and local admins are SQL `sysadmin` on hotel-sql. |
| `linuxguests` | Linux (Non-domain) | `labadmin` | **the lab password** (same) | ✅ **Yes**. It covers hotel-java and hotel-pg (`labadmin` has sudo NOPASSWD). |
| `sqlauth` | SQL Server authentication | – | – | ⏭️ **Skip**. Not needed, because `winguests` already gives Windows auth to SQL. (`sa` is disabled, and `hotel_app` lacks server-level rights.) |
| `pgauth` | PostgreSQL (preview) | `catalyst_discovery` | **the lab password** (same) | ✅ **Yes**. Without it, PostgreSQL never shows up under **Databases** and the PostgreSQL assessment in [04](04-assess-business-case.md) / [11](11-postgres-assessment.md) has nothing to assess. Labs deployed with **v0.1.6 or later** create this read-only role automatically. **Older labs:** run the one-time fix below first. |

> The lab password is the one you typed in the **Deploy to Azure** form. Forgot it? It's stored in the lab Key Vault `kv-<prefix>-…` as secret **`lab-admin-password`**. Every `labadmin` account uses it: the host, the 6 guest VMs and `hotel-legacy-phys`.

3. **Start discovery**.

> **Already started discovery without `pgauth`?** No problem. Go back to the appliance page (`https://192.168.10.20:44368`), select **Add credentials** in Step 3, add `pgauth` as above, and save. If **Add credentials** is greyed out, your Azure sign-in on the appliance has expired ("The Azure user account was logged out"): scroll up to section 1, click **Login**, finish the device-code sign-in, and the button becomes active. The appliance uses new credentials on its next cycle; you don't need to restart discovery.

#### One-time fix for labs deployed before v0.1.6 (creates `catalyst_discovery`)

Your lab is older than v0.1.6 if `pgauth` validation fails with *password authentication failed* or *role "catalyst_discovery" does not exist*.

Run this on **HV-HOST01** (Bastion → PowerShell). It connects to hotel-pg over SSH and creates a **read-only** PostgreSQL login that can only read settings and statistics. It can't read or change hotel data.

```powershell
ssh labadmin@192.168.10.15
```

Type the lab password if asked, then paste:

```bash
cd /tmp
sudo -u postgres psql
```

> `cd /tmp` avoids a harmless *could not change directory to "/home/labadmin"* warning. To check whether the role already exists, run `sudo -u postgres psql -tAc "SELECT rolname FROM pg_roles WHERE rolname='catalyst_discovery'"`. No output means it doesn't exist yet.

Inside `psql` (the prompt changes to `postgres=#`), paste this. **Replace `<lab password>`** with your lab password and keep the single quotes:

```sql
CREATE ROLE catalyst_discovery LOGIN PASSWORD '<lab password>';
GRANT pg_read_all_settings, pg_read_all_stats, pg_monitor TO catalyst_discovery;
GRANT CONNECT ON DATABASE postgres, loyalty TO catalyst_discovery;
\c loyalty
GRANT USAGE ON SCHEMA public TO catalyst_discovery;
\q
```

Type `exit` to leave hotel-pg. Then add `pgauth` on the appliance as described above.

> If your password contains a single quote `'`, type it twice inside the quotes (e.g. `Pa''ss`).

### F. Verify in the portal

Catalyst's left menu is grouped **Discover / Decide / Plan / Execute / Manage**. Everything for this step is under **Discover**:

1. After ~15 min: **Discover → Infrastructure** (or **All inventory**) shows **6 servers**: hotel-web, hotel-svc, hotel-sql, hotel-java, hotel-pg, hotel-files. The appliance itself may also appear.
2. Within a few hours:
   - **Discover → Databases**: `hotel-sql\MSSQLSERVER` (2016 SP2 Express, DB `HotelDb`) and PostgreSQL 14 (preview; needs `pgauth`).
   - **Discover → Web apps**: IIS hotel-web and hotel-svc; Tomcat `loyalty`.
   - Open a server for its **software inventory**.
3. **Discover → Dependency analysis** (agentless): pick hotel-web and view the map. Expected edges:
   - hotel-web → hotel-sql:1433
   - hotel-web → hotel-svc:80
   - hotel-svc → hotel-sql:1433
   - hotel-java → hotel-pg:5432

📸 *Screenshot placeholder: dependency map showing hotel-web connected to hotel-sql (1433) and hotel-svc (80).*

> **Why the map may show only hotel-java → hotel-pg at first.** The appliance doesn't watch traffic. Every **5 minutes** it lists the connections that are open *at that moment*, then uploads them every **6 hours**.
> - Tomcat keeps its PostgreSQL connections open permanently, so java → pg shows up first.
> - The Windows tiers only connect while someone uses the website.
>
> For that reason the host runs a small **read-only traffic generator**, scheduled task `ModernHotelTraffic` (`C:\Lab\scripts\Start-HotelTraffic.ps1`). It requests price quotes, the Rooms and Guests pages and the loyalty API every 30 seconds. It's installed automatically from **v0.1.7**; older labs can install it with [99 → Dependency map](99-troubleshooting.md#dependency-map-shows-only-hotel-java--hotel-pg).
> - Allow **6–24 hours** after traffic starts.
> - Set the map's time range to **Last 7 days**.
> - hotel-files stays on its own. Nothing calls it except people opening the share, which is realistic.

> **Action center → 60006 "Server reachable but access denied" on azmigrate-appliance:** expected and harmless. The appliance is a Hyper-V guest too, so it discovers itself, but the `winguests` credential (`labadmin`) isn't an admin on the appliance's own Windows. You never migrate the appliance, so ignore it. That's why the page reads "6 out of 7 servers".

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
