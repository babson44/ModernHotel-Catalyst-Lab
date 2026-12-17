# 01b – What happens when you click "Deploy to Azure" (step by step)

<!-- journey:header -->
<sub>🗺️ [Journey](START-HERE.md) › [1 Prepare](00-prereqs.md) › **2 Deploy** › [3 Discover](02-discover-appliance.md) › [4 Assess](04-assess-business-case.md) › [5 Plan waves](05-wave-planning.md) › [6 Migrate](05b-execute-waves.md) › [7 Code and AI](13-code-insights-modernize-cli.md)</sub>

| Stage | Needed for | Who | ⏳ Meanwhile you can |
|---|---|---|---|
| **2 Deploy** | 📖 Recommended reading while the bootstrap runs | ⚙️ Automated (you watch) | [See the list](START-HERE.md#while-you-wait) |
<!-- /journey:header -->

This page explains in plain English everything the lab does, in the order it happens. It covers what gets created
and why, how long each step takes, and how you check progress yourself.

**The short version**

| Stage | Where it runs | How long | You do anything? |
|---|---|---|---|
| A. Before you click | Your laptop | 5 min | Run the preflight check once per subscription/region |
| B. Azure deployment | Azure portal (ARM) | ~20–30 min | Fill in the form, then wait |
| C. Host setup | Inside the Hyper-V host VM `vm-mhcat-hv` | ~2½–3½ hours | Nothing. Optionally watch progress |
| D. "Physical" server setup | Inside `hotel-legacy-phys` | ~20 min (runs in parallel with C) | Nothing |
| E. Check it's finished | Bastion → each VM | 2 min | Run the check commands for **that** VM (E1 host, E2 physical) |
| F. The Catalyst journey | Azure portal + host | Your pace | Yes: follow docs 02 → 14 |

---

## A. Before you click (one time per subscription + region)

**Why:** Some regions can't create the big VM or the Catalyst project. Some subscriptions also have resource
providers that are off. Otherwise you'd only find out halfway through the deployment.

In [Azure Cloud Shell](https://shell.azure.com) (PowerShell or Bash), or from the repo folder on your laptop signed in with `az login`:

```bash
# Step 0.1 - which region works for me? (read-only)
git clone --depth 1 https://github.com/babson44/ModernHotel-Catalyst-Lab; cd ModernHotel-Catalyst-Lab
pwsh ./scripts/Test-LabPrerequisites.ps1 -FindRegion
```

```bash
# Step 0.2 - replace YOUR_REGION with a BEST/OK region from YOUR Step 0.1 table (e.g. swedencentral):
pwsh ./scripts/Test-LabPrerequisites.ps1 -Fix -Location YOUR_REGION
```

On a Windows laptop without PowerShell 7, drop the `pwsh` prefix and run the script from Windows PowerShell.

It checks:
- your permissions (you need Owner, or Contributor plus User Access Administrator)
- that the host and physical-server sizes are available to your subscription in the region (and suggests alternatives if not)
- vCPU quota, including what the wave targets will need later
- the Catalyst project region
- the resource providers and the `AllowBringYourOwnPublicIpAddress` feature flag (MCAPS subscriptions need it for the Bastion and NAT public IPs)
- whether the wave targets (App Service, Container Apps, AKS, SQL MI, PostgreSQL, Storage Mover) can be created in the region

`-Fix` registers the missing providers and the feature flag. Nothing else is changed. A feature flag can stay *Pending* for 10-15 minutes, so re-run until it says **READY**.

When it says **READY**, create a **new, empty resource group in that same region**.

---

## B. The Azure deployment (what the portal creates, one by one)

### B1. The form you fill in

| Field | What it means | Typical value |
|---|---|---|
| Subscription / Resource group | Where everything goes. Use the new empty RG | `Catalyst03-rg` |
| Region | Comes from the RG. Every VM and network is created here | Central US |
| Name prefix | Short tag at the start of every resource name | `mhcat` |
| Admin username / password | Login for the host, every nested server and the physical server | `labadmin` / your password (12+ characters) |
| Host VM size | The big VM that runs Hyper-V | `Standard_E16s_v5` (16 vCPU, 128 GB RAM) |
| Auto-shutdown time | Turns the VMs off daily to save money | `1900` UTC |
| Everything else | Leave the defaults | |

### B2. What gets created, in order

Azure builds things in "waves". Each wave starts when the things it needs are ready.

**Wave 1: network and platform (run at the same time, ~3–5 min)**

| # | Resource | Name | Why it exists |
|---|---|---|---|
| 1 | NAT gateway + public IP | `ng-mhcat`, `pip-ng-mhcat` | Gives the VMs **outbound** internet (to download Windows, Ubuntu, apps). Nothing can come **in** from the internet. |
| 2 | 5 network security groups + 1 route table | `nsg-hyperv-host-…`, `nsg-physical-…`, `nsg-replication-…`, `nsg-lz-…`, `nsg-sqlmi-…` | Firewalls: allow Bastion and lab traffic, block internet inbound. The SQL MI ones are pre-made so doc 07 can drop SQL MI straight in. |
| 3 | "On-prem" VNet `10.10.0.0/16` | `vnet-onprem-mhcat` | Pretends to be the hotel's datacenter network. Subnets: host `10.10.1.0/24`, physical `10.10.2.0/24`, replication `10.10.3.0/24`, private endpoints `10.10.10.0/24`, Bastion `10.10.250.0/26`. |
| 4 | "Landing zone" VNet `10.20.0.0/16` | `vnet-lz-mhcat` | Empty "Azure side" where migrated things will land. It has subnets ready for migrated VMs, test migration, App Service, Container Apps, AKS, SQL MI and private endpoints. |
| 5 | VNet peering (both ways) | `peer-onprem-to-lz`, `peer-lz-to-onprem` | Simulates the VPN/ExpressRoute link between on-prem and Azure. |
| 6 | Log Analytics workspace | `log-mhcat` | Central place for logs (Key Vault audit now, monitoring later). |
| 7 | Key Vault | `kv-mhcat-<random>` | Safe place for passwords. Stores your admin password as `lab-admin-password`. The host later adds 2 generated database passwords. |
| 8 | Azure Catalyst (Migrate) project | `migr-mhcat` | The project you'll use for discovery, assessment and migration. Metadata only, so it can sit in a different region (e.g. Central US). |
| 9 | Recovery Services vault | `rsv-mhcat` | Used by Hyper-V replication/backup scenarios. |

**Wave 2: needs the network (~5–15 min)**

| # | Resource | Name | Why it exists |
|---|---|---|---|
| 10 | Key Vault private endpoint + private DNS zone | `pe-kv-mhcat`, `privatelink.vaultcore.azure.net` | Lets the host reach Key Vault **inside** the network. Required in Microsoft-internal subscriptions, where a policy turns off public access to every Key Vault. |
| 11 | Azure Bastion (Standard) + public IP | `bas-mhcat`, `pip-bas-mhcat` | Your secure "remote desktop in the browser". VMs have no public IP. Bastion is the **slowest** item (~10–15 min). |
| 12 | **Hyper-V host VM** | `vm-mhcat-hv` (computer name `HV-HOST01`) | The heart of the lab. Windows Server 2022, E16s_v5, 256 GB OS disk + **1 TB data disk**, managed identity (so it can read Key Vault without a password), auto-shutdown schedule. |
| 13 | **"Physical" server VM** | `hotel-legacy-phys` (computer name `HOTEL-PHYS01`) | A plain Azure VM running Windows Server **2016** that plays a physical box in the server room. Used for the agent-based migration scenario. B2ms, auto-shutdown. |
| 14 | Setup extension on the physical server | `PhysicalServerSetup` | Copies the setup script onto `hotel-legacy-phys` and starts it (see section D). |

**Wave 3: needs the host + Key Vault + private endpoint (~2 min)**

| # | Resource | Name | Why it exists |
|---|---|---|---|
| 15 | Role assignment | Key Vault Secrets Officer → host identity | Allows the host to **read** your password and **write** the generated DB passwords. |
| 16 | Setup extension on the host | `LabBootstrap` | Downloads the 18 lab scripts (pinned to the release tag, e.g. `v0.1.9`) to `C:\Lab\scripts`, saves settings to `C:\Lab\config.json`, creates a Windows scheduled task called **`ModernHotelLabBootstrap`** and starts it. It finishes in seconds. |

When every row shows **Succeeded** in *Resource group → Deployments*, **Azure's part is done.**

> ⚠️ "Deployment succeeded" does **not** mean the lab is ready. It only means the VMs exist and the setup task
> started. The real work now happens **inside** the host for the next 2–3 hours (section C).

---

## C. Inside the Hyper-V host: the automatic setup (13 steps)

### How it runs

- The scheduled task `ModernHotelLabBootstrap` runs as **SYSTEM**, at every startup (1 minute after boot).
- **Nobody needs to be logged in.** Signing in through Bastion just lets you watch.
- It's a **"state machine"**: after each step it writes its progress to `C:\Lab\state.json`. If the host
  reboots, or auto-shutdown turns it off, it **continues where it stopped** next time the host starts.
- Each step is tried **up to 3 times**.
  - If one of the first 7 steps (the "critical" ones) still fails, setup **stops** and says *Failed*.
  - If a later step fails, it records a *Warning* and carries on, so one broken app doesn't block the rest.
- Script: `C:\Lab\scripts\Initialize-LabHost.ps1`. Settings for all servers: `C:\Lab\scripts\LabManifest.psd1`.

### The steps

| # | Step (phase name) | What it does, in plain English | Why | Time | Critical? |
|---|---|---|---|---|---|
| 1 | **Disk** | Finds the empty 1 TB data disk, formats it as `F:` (label `LabData`), creates `F:\Lab\media`, `artifacts`, `base`, `vms`, `appliance`. Excludes that folder from antivirus scanning. | All ISOs and virtual disks live here, not on C:. Antivirus scanning multi-GB files would slow everything 5–10×. | 1 min | Yes |
| 2 | **HyperV** | Installs the Windows roles **Hyper-V**, **DNS Server**, **DHCP Server** plus their admin tools, then **reboots** the host. After the reboot it checks the hypervisor really runs (nested virtualization) and sets `F:\Lab\vms` as the default VM folder. | Hyper-V runs the "on-prem" servers. DNS and DHCP make the private network behave like a real datacenter. | 10 min | Yes |
| 3 | **Network** | Creates the virtual switch **`LabNAT`**, gives the host `192.168.10.1`, and turns on **NAT** so guests can reach the internet through the host. Creates DNS zone **`modernhotel.lab`** with a name for every server, forwarding everything else to Azure DNS. Sets up DHCP (only used by the appliance, which gets a reserved `192.168.10.20`). Adds the names to the host's hosts file and enables **WinRM**. | Guests need an IP, names, and internet to install software. WinRM is how the Catalyst appliance later discovers the Hyper-V host. | 2 min | Yes |
| 4 | **Secrets** | Reads `lab-admin-password` from Key Vault using the host's managed identity. Then creates (once) 2 random passwords in Key Vault: `hotel-sql-app-password` and `loyalty-pg-app-password`. | No password is ever stored in a file. Everything comes from Key Vault when needed. | <1 min | Yes |
| 5 | **Media** | Downloads several items **in parallel** (see the list below). | Everything needed to build and fill the servers. | 20–45 min | Yes (OS images only) |
| 6 | **GuestDisks** | **Windows:** builds one "base" disk from the ISO (Windows Server 2016 Datacenter), then makes a full copy for each of the 4 Windows servers. It injects the computer name, `labadmin` and your password into each copy, so they skip the setup wizard on first boot. **Linux:** converts the Ubuntu image to a Hyper-V disk, copies it for the 2 Linux servers, and makes a small "seed" disk for each with its name, static IP and an SSH key (stored on the host in `C:\Lab\ssh`). | Fully unattended builds: no clicking through Windows/Ubuntu installers. | 30–45 min | Yes |
| 7 | **GuestVMs** | Creates the 6 Hyper-V VMs (Generation 2, **Secure Boot off**), sets CPU and RAM, sets them to **start automatically** whenever the host starts (staggered 20 s apart), and powers them on. | Secure Boot must be off because Catalyst's Hyper-V migration doesn't support it. Auto-start means you never start them by hand. | 2 min | Yes |
| 8 | **WaitGuests** | Waits for each server to finish first boot. **Windows** (via "PowerShell Direct", straight through Hyper-V, no network needed): sets static IP, gateway and DNS, enables WinRM and file sharing. **Linux** (via SSH): sets the password and enables password SSH (Catalyst discovery logs in with username/password), checks Hyper-V tools. | Gets every server reachable on the lab network, the way a real on-prem server would be. | 15–30 min | No |
| 9 | **Workloads** | Installs the hotel applications from the GitHub release (see the list of servers below). Order: SQL → PostgreSQL → Files → WCF service → Web → Java, so each app's database exists before the app. | This is the "legacy hotel estate" you'll migrate and modernize. | 30–60 min | No |
| 10 | **SmokeTest** | Calls each app and port (7 checks, list below) and records PASS/FAIL. | Proves the estate really works **before** you migrate it. | 2 min | No |
| 11 | **Appliance** | Unzips the Azure Catalyst appliance package, imports it as VM **`azmigrate-appliance`** (8 vCPU, 32 GB, reserved IP `192.168.10.20`) and starts it. | Saves you the ~1-hour download/import. **Registering it to your project is manual** (doc 02), because it needs your Azure sign-in and a project key. | 15–20 min | No |
| 12 | **Tools** | Downloads the installers you'll need later into `C:\Lab\tools`: Site Recovery provider (Hyper-V replication), Catalyst Collector, and the appliance installer scripts (Hyper-V and physical). Also installs the **GitHub CLI** and puts **5 shortcuts on the desktop**: *Lab status*, *Lab status (live)*, *Hyper-V Manager*, *Lab tools*, *Lab scripts*. | Ready-to-use for the later docs; no hunting for download links. | 5 min | No |
| 13 | **Finalize** | Runs every health check one last time and writes the final **`C:\Lab\LAB-STATUS.md`**. | One file that tells you "the lab is ready". | 1 min | No |

**Downloads in step 5 (Media)**

| Item | Size | Used for |
|---|---|---|
| Windows Server 2016 evaluation ISO (falls back to 2019/2022 if the link is retired) | ~5–6 GB | The 4 Windows servers |
| Ubuntu 22.04 cloud image | ~0.6 GB | The 2 Linux servers |
| qemu-img tool | small | Converts the Ubuntu image to Hyper-V format |
| SQL Server 2016 SP2 Express package (falls back to 2019) | ~0.45 GB | hotel-sql |
| .NET Framework 4.8 | ~0.1 GB | hotel-web, hotel-svc |
| Azure Catalyst Hyper-V appliance | ~7.5 GB | azmigrate-appliance |
| 5 release files from GitHub (`hotel-web-legacy.zip`, `hotel-svc-legacy.zip`, `hotel-db-sqlserver.sql`, `loyalty.war`, `loyalty-db-postgres.sql`) | small | The apps and databases |

**The servers it builds (the "on-prem hotel estate")**

| Server | OS | IP / name | What's installed (step 9) | Migration story |
|---|---|---|---|---|
| `hotel-sql` | Windows Server 2016 | `192.168.10.13` / `hotel-sql.modernhotel.lab` | SQL Server 2016 Express with the **HotelDb** database and a least-privilege `hotel_app` login (`sa` disabled) | SQL Server → Azure SQL Managed Instance (doc 07) |
| `hotel-pg` | Ubuntu 22.04 | `.15` | PostgreSQL 14 with the **loyalty** database | PostgreSQL → Azure Database for PostgreSQL (doc 11) |
| `hotel-files` | Windows Server 2016 | `.16` | SMB share **HotelDocs** filled with sample documents | File server → Azure Files (doc 12) |
| `hotel-svc` | Windows Server 2016 | `.12` | IIS + .NET 4.8 + the legacy **WCF** reservation/rates service | WCF → containers on AKS (doc 09) |
| `hotel-web` | Windows Server 2016 | `.11` | IIS + .NET 4.8 + the **Grand Azure Hotel** ASP.NET MVC 5 website (connection string encrypted) | .NET → App Service with GitHub Copilot (doc 08) |
| `hotel-java` | Ubuntu 22.04 | `.14` | Java 8 + Tomcat 9 + the **loyalty** Spring Boot app | Java → Azure Container Apps (doc 10) |
| `azmigrate-appliance` | Windows (from Microsoft) | `.20` | Azure Catalyst appliance, **not yet registered** | Discovers all of the above (doc 02) |

**The 7 smoke tests (step 10)**

| Test | What it checks | Expected |
|---|---|---|
| hotel-web health | `http://192.168.10.11/health` | `OK` |
| hotel-web home | `http://192.168.10.11/` | page contains "Grand Azure Hotel" |
| hotel-svc health | `http://192.168.10.12/ReservationService.svc/rest/health` | `"status":"OK"` |
| hotel-java health | `http://192.168.10.14:8080/loyalty/actuator/health` | `UP` |
| hotel-sql | TCP port 1433 open | open |
| hotel-pg | TCP port 5432 open | open |
| hotel-files | TCP port 445 open | open |

---

## D. Inside `hotel-legacy-phys` (the "physical" server), in parallel

The `PhysicalServerSetup` extension copies `Initialize-PhysicalServer.ps1` to `C:\LabPhys` and starts a SYSTEM
scheduled task, **`ModernHotelPhysicalSetup`**. That task:

1. Installs IIS and **.NET Framework 4.8**, rebooting once if needed. It resumes by itself after the reboot.
2. Downloads `hotel-web-legacy.zip` from the release.
3. Deploys the Grand Azure Hotel website in **XML data mode** (no database), so the box is self-contained like an
   old standalone server.

Progress: `C:\LabPhys\logs\setup.log` and `C:\LabPhys\state.json` (connect to `hotel-legacy-phys` with Bastion and use
commands **P1–P3** in section E2. The host commands H1–H7 don't work here). Takes ~20 min. It doesn't use Key Vault.

---

## E. How to check progress (copy-paste commands)

There are **two different VMs** to check. They have different folders, so each has its **own** commands.
A command from one VM will **not** work on the other: you'll get red "Cannot find path" errors.

| | **Hyper-V host** | **"Physical" server** |
|---|---|---|
| Azure VM name (portal) | `vm-mhcat-hv` | `hotel-legacy-phys` |
| Computer name (inside Windows) | `HV-HOST01` | `HOTEL-PHYS01` |
| What it is | The "server room": runs the 6 hotel servers + the Catalyst appliance as nested VMs | A single old Windows box running the legacy hotel website |
| Windows version | Windows Server **2022** | Windows Server **2016** |
| Size | `Standard_E16s_v5` (16 vCPU, 128 GB RAM) | `Standard_B2ms` (2 vCPU, 8 GB RAM) |
| IP address | `10.10.1.4` | `10.10.2.4` |
| Disks | **C:** 256 GB (Windows)  ·  **F:** 1 TB, label `LabData` (media + nested VM disks)  ·  no temp disk | **C:** 127 GB (Windows)  ·  **D:** 16 GB `Temporary Storage` (Azure temp disk, wiped on stop. Never used by the lab) |
| Lab folders | `C:\Lab` (scripts, logs, tools, keys, state)  ·  `F:\Lab` (media, artifacts, VM disks) | `C:\LabPhys` (logs, downloads, state)  ·  `C:\inetpub\hotelweb` (website) |
| Background setup task | `ModernHotelLabBootstrap` | `ModernHotelPhysicalSetup` (deletes itself when finished) |
| Main log | `C:\Lab\logs\bootstrap.log` | `C:\LabPhys\logs\setup.log` |
| Setup takes | ~2½–3½ hours | ~20 minutes |
| Commands to use | **E0, then H1–H7** | **E0, then P1–P3** |

**How to connect (same for both):** portal → open the VM (`vm-mhcat-hv` **or** `hotel-legacy-phys`) → **Connect → Bastion**
→ user `labadmin` + your password. Then open **Windows PowerShell as Administrator** (Start → type *PowerShell* →
right-click → *Run as administrator*).

> 💡 **Paste tip:** Bastion can reverse the order of multi-line pastes. Every command below is **one line** on
> purpose. Paste with the Bastion clipboard (the `>>` arrows on the left edge of the browser), then press Enter.
> Type `cls` + Enter first if the window is full of old output.

### E0. First, on either VM: "Which VM am I on, and what disks does it have?"

```powershell
"Computer: $env:COMPUTERNAME"; Get-Volume | Where-Object DriveLetter | Sort-Object DriveLetter | Format-Table DriveLetter, FileSystemLabel, @{n='SizeGB';e={[math]::Round($_.Size/1GB)}}, @{n='FreeGB';e={[math]::Round($_.SizeRemaining/1GB)}} -AutoSize
```

| You see | You are on | Use |
|---|---|---|
| `Computer: HV-HOST01`, drives **C** (~256 GB) and **F** `LabData` (~1024 GB) | the Hyper-V host `vm-mhcat-hv` | **E1 (H1–H7)** |
| `Computer: HOTEL-PHYS01`, drives **C** (~127 GB) and **D** `Temporary Storage` (~16 GB) | the physical server `hotel-legacy-phys` | **E2 (P1–P3)** |

On the host, **F:** appears only after setup step 1 (*Disk*), a few minutes after deployment. If it's missing later, see section G.

---

### E1. On the Hyper-V host `vm-mhcat-hv` only

**H1) Where is it now? (the most useful one)**

```powershell
if(-not(Test-Path C:\Lab\state.json)){"C:\Lab\state.json not found: you are NOT on vm-mhcat-hv (run E0), or setup has not started yet"}else{$s=Get-Content C:\Lab\state.json -Raw|ConvertFrom-Json; "OVERALL: $($s.Status)   STEP: $($s.CurrentPhase)"; $s.Phases.PSObject.Properties|%{"{0,-12} {1,-14} tries={2}  {3}" -f $_.Name,$_.Value.Status,$_.Value.Attempts,$_.Value.Error}; $log=Get-ChildItem C:\Lab\logs|Sort-Object LastWriteTime|Select-Object -Last 1; "--- $($log.Name) ---"; Get-Content $log.FullName -Tail 20}
```

| You see | Meaning |
|---|---|
| `OVERALL: Running` | Working normally. `STEP:` tells you which of the 13 steps (section C) |
| `OVERALL: Completed` | Finished, everything passed |
| `OVERALL: CompletedWithWarnings` | Finished, but a non-critical step had a problem. The lab is usable; look for the step that says `Warning` and see section G |
| `OVERALL: Failed` | A critical step failed 3 times. The last log lines say why (section G) |
| A step showing `RebootPending` | The host is about to reboot or just did; Bastion disconnects. Reconnect in ~3 min |

**H2) Watch the log live** (Ctrl+C stops *watching*; setup keeps running)

```powershell
Get-Content C:\Lab\logs\bootstrap.log -Tail 30 -Wait
```

**H3) Is the background task running?**

```powershell
Get-ScheduledTask -TaskName ModernHotelLabBootstrap | Select-Object TaskName, State
```

`Running` = actively working. `Ready` = not running right now: either finished, or stopped on a failure (run H1).

**H4) Which nested servers exist, and are they on?**

```powershell
Get-VM | Select-Object Name, State, Uptime, @{n='IP';e={$_.NetworkAdapters.IPAddresses -join ','}} | Format-Table -AutoSize
```

When finished: **7 VMs, all `Running`**: `hotel-web` .11, `hotel-svc` .12, `hotel-sql` .13, `hotel-java` .14,
`hotel-pg` .15, `hotel-files` .16 (all `192.168.10.x`) and `azmigrate-appliance` .20. The list (and Hyper-V Manager)
is **empty until step 7**; that's normal for the first ~1–1½ hours.

**H5) Full health report with live app checks** (after setup, or anytime)

```powershell
C:\Lab\scripts\Get-LabStatus.ps1
```

Shows every step, every nested VM, and the **7 smoke tests** (PASS/FAIL). The same report is in
`C:\Lab\LAB-STATUS.md` (desktop shortcut **Lab status**).

**H6) Are the big downloads moving?** (useful during step 5, *Media*)

```powershell
$d=(Get-Volume -FileSystemLabel LabData).DriveLetter; Get-ChildItem "${d}:\Lab\media" -Recurse -File | Select-Object Name, @{n='GB';e={[math]::Round($_.Length/1GB,2)}}, LastWriteTime | Format-Table -AutoSize
```

Run it twice a minute apart. If the GB numbers grow (files ending in `.partial` are still downloading), it's working.

**H7) Is the physical server up?** (checks `hotel-legacy-phys` from the host, without signing in to it)

```powershell
try{"hotel-legacy-phys: " + (Invoke-WebRequest http://10.10.2.4/health -UseBasicParsing -TimeoutSec 15).Content}catch{"hotel-legacy-phys: not answering - $($_.Exception.Message)"}
```

`hotel-legacy-phys: OK...` = its website works. Not answering = it's still setting up or stopped; use E2 on it.

---

### E2. On the physical server `hotel-legacy-phys` only

**P1) Is it ready? (the most useful one)**

```powershell
if(Test-Path C:\LabPhys\state.json){Get-Content C:\LabPhys\state.json}else{"C:\LabPhys\state.json not found: you are NOT on hotel-legacy-phys (run E0), or setup has not started yet"}; "--- last log lines ---"; Get-Content C:\LabPhys\logs\setup.log -Tail 15 -ErrorAction SilentlyContinue; try{"Website: " + (Invoke-WebRequest http://localhost/health -UseBasicParsing -TimeoutSec 15).Content}catch{"Website: not answering yet"}
```

| You see | Meaning |
|---|---|
| `"Status": "Completed"` and `Website: OK...` | Ready. Nothing to do. (Labs built before v0.1.5 may still show an old `"Error"` line from an earlier failed try: ignore it when Status is Completed) |
| `"Status": "Running"` | Still working (.NET 4.8 install + one reboot is the slow part). Run it again in a few minutes |
| `"Status": "Failed"` | Read `"Error"` and the last log lines; fix the cause, then run `Start-ScheduledTask -TaskName ModernHotelPhysicalSetup` |
| `state.json not found` | Run E0 to confirm you're on `HOTEL-PHYS01`. If you are, the setup extension never ran: portal → `hotel-legacy-phys` → **Extensions + applications** → `PhysicalServerSetup` |

**P2) Watch the log live** (Ctrl+C stops *watching*)

```powershell
Get-Content C:\LabPhys\logs\setup.log -Tail 30 -Wait
```

**P3) What's installed? (.NET version, website, setup task)**

```powershell
".NET 4.x release: " + (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\NET Framework Setup\NDP\v4\Full').Release + "  (528040 or higher = .NET 4.8)"; Import-Module WebAdministration -ErrorAction SilentlyContinue; if(Get-Command Get-Website -ErrorAction SilentlyContinue){Get-Website | Format-Table Name, State, PhysicalPath -AutoSize}else{"IIS: not installed yet (setup still running)"}; $t=Get-ScheduledTask -TaskName ModernHotelPhysicalSetup -ErrorAction SilentlyContinue; if($t){"Setup task: $($t.State)"}else{"Setup task: gone (normal once setup has completed)"}
```

When finished: release **528040 or higher**, `Default Web Site` **Started** with path `C:\inetpub\hotelweb`, and the
setup task gone. You can also open Internet Explorer on the VM to **http://localhost**: you see the Grand Azure Hotel
site titled *"Reporting (physical server)"*.

---

**Where the logs are**

| VM | File | Contents |
|---|---|---|
| `vm-mhcat-hv` | `C:\Lab\logs\bootstrap.log` | Everything, in order |
| `vm-mhcat-hv` | `C:\Lab\logs\<Step>.log` (e.g. `Media.log`, `Workloads.log`) | Just that step |
| `vm-mhcat-hv` | `C:\Lab\state.json` | Machine-readable progress (what H1 reads) |
| `vm-mhcat-hv` | `C:\Lab\LAB-STATUS.md` | Human-readable summary (desktop shortcut *Lab status*) |
| `hotel-legacy-phys` | `C:\LabPhys\logs\setup.log` | Everything, in order |
| `hotel-legacy-phys` | `C:\LabPhys\state.json` | Progress (what P1 reads) |

---
## F. How you know it's 100% done

All of these are true:

1. On the host, H1 shows **`OVERALL: Completed`** and every step is `Done`. (`CompletedWithWarnings` with only *Tools* on `Warning` is also fine.)
2. Hyper-V Manager lists **7 VMs, all Running**: hotel-sql, hotel-pg, hotel-files, hotel-svc, hotel-web, hotel-java,
   azmigrate-appliance.
3. `C:\Lab\LAB-STATUS.md` shows **7/7 smoke tests PASS**.
4. On the host, open **http://hotel-web** in a browser and you see the **Grand Azure Hotel** website. Windows Server 2022 has no Edge; to get a browser, see
   [01c](01c-apps-and-access.md#d-a-browser-on-the-host) C3.
5. The desktop has the 5 lab shortcuts.
6. On `hotel-legacy-phys`, P1 shows **`"Status": "Completed"`** and `Website: OK`.

**Next:** [01c – your apps, URLs and sign-ins](01c-apps-and-access.md) explains what runs on each server, how to open it,
and gives a one-line health check of every app.

---

## G. If something fails

1. Run H1 on the host (or P1 on `hotel-legacy-phys`) and read the error next to the failed step plus the last log lines.
2. Common causes:

   | Failed step | Typical cause | Fix |
   |---|---|---|
   | Secrets (HTTP 403) | Policy disabled Key Vault public access and no private endpoint | Template now creates it automatically; see doc 99 |
   | HyperV | Host size without nested virtualization, or Hyper-V won't start on a v6 size | Redeploy with a v5/v4 size from [00b](00b-regions-and-sizes.md) |
   | Media | A Microsoft download link moved | Update the URL in `LabManifest.psd1`, then resume |
   | WaitGuests / Workloads | A server was slow on first boot | Just resume. These steps retry and skip finished work |
   | `hotel-legacy-phys`: P1 says *not a valid value for the Mode variable* | Bug in labs built before v0.1.4 | One-line fix in [99-troubleshooting.md](99-troubleshooting.md#hotel-legacy-phys-setup-fails-not-a-valid-value-for-the-mode-variable) |
   | `http://hotel-svc/ReservationService.svc` shows *unable to process the request due to an internal error* (REST URLs work) | Bug in labs built before v0.1.5 | One-line fix in [99-troubleshooting.md](99-troubleshooting.md#hotel-svc-page-reservationservicesvc-says-unable-to-process-the-request-due-to-an-internal-error) |

3. **Resume** (picks up at the failed step; finished steps are skipped):

   ```powershell
   Start-ScheduledTask -TaskName ModernHotelLabBootstrap
   ```

4. **Redo one step and everything after it** (e.g. re-install the apps):

   ```powershell
   powershell -ExecutionPolicy Bypass -File C:\Lab\scripts\Initialize-LabHost.ps1 -Mode Run -ResetPhase Workloads
   ```

   To redo the apps on **one** server only, add `-Guest hotel-sql` (or `hotel-java`, etc.) to the end of that line.

More in [99-troubleshooting.md](99-troubleshooting.md).

---

## H. Day to day

| Situation | What happens / what to do |
|---|---|
| Auto-shutdown at 19:00 UTC | Host and physical server power off; nested servers shut down cleanly first. |
| Next morning | Portal → start `vm-mhcat-hv` (and `hotel-legacy-phys`). All 7 nested VMs start **by themselves** ~1–4 min later. If setup wasn't finished, it **resumes by itself**. |
| Passwords | Your admin password works everywhere (`labadmin`). Linux also accepts the host's SSH key `C:\Lab\ssh\id_ed25519`. DB passwords are in Key Vault; [01c](01c-apps-and-access.md) C1 shows them. |
| Open a nested server | Hyper-V Manager → double-click it. Or from the host: `mstsc /v:hotel-web`, `ssh labadmin@hotel-java`. |
| Cost | Main costs are the E16s_v5 host (only while running), the 1 TB Premium disk, and Bastion Standard (hourly while it exists). Delete the RG when done. |

---

## I. Then: the Azure Catalyst journey (manual, at your pace)

Your lab is ready. From here, follow **[Start here](START-HERE.md)**: pick a [path](START-HERE.md#pick-your-path), then
work through stages 3 → 7. The next page is [02 – Discover with the appliance](02-discover-appliance.md). The steps
that need a person are in the [checklist](START-HERE.md#checklist).

<!-- journey:footer -->

---

**✅ Done when:** every check in [section F](#f-how-you-know-its-100-done) passes.

| Previous | | Next |
|:---|:---:|---:|
| ⬅️ [01 – Deploy](01-deploy.md) | 🗺️ [Journey](START-HERE.md) | [01c – Apps, URLs and sign-ins](01c-apps-and-access.md) ➡️ |
<!-- /journey:footer -->
