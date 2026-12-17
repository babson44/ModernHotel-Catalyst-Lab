# 05b – Execute the waves (Preview)

<!-- journey:header -->
<sub>🗺️ [Journey](START-HERE.md) › [1 Prepare](00-prereqs.md) › [2 Deploy](01-deploy.md) › [3 Discover](02-discover-appliance.md) › [4 Assess](04-assess-business-case.md) › [5 Plan waves](05-wave-planning.md) › **6 Migrate** › [7 Code and AI](13-code-insights-modernize-cli.md)</sub>

| Stage | Needed for | Who | ⏳ Meanwhile you can |
|---|---|---|---|
| **6 Migrate** | 🟢 Required · path B · **the runbook**: the deep dives 06–12 hang off it | 👤 You + Catalyst + Copilot | Run Waves 0 and 1 while SQL MI (Wave 2) is created |
<!-- /journey:header -->

> **Goal:** take the waves you committed in [05](05-wave-planning.md) from *Pending configuration* to *Completed*, one
> wave at a time, the way a real migration project does it.
> **Time:** Wave 0 ≈ 1 h · Wave 1 ≈ 1–2 h · Wave 2 ≈ half a day (SQL MI creation) · Wave 3 ≈ 2 h
> **Cost:** each wave's targets are created just before you run it. Remove them when you're done (see [Cleanup](#cleanup)).

> [!NOTE]
> **This page is the runbook: the order of work.** The deep dives (06–12) explain how to move each workload, and this
> page sends you to them at the right moment. Overview: [How the migration guides fit together](START-HERE.md#migration-docs).

## The idea in one minute

A **wave** is a group of workloads that cut over together. Catalyst doesn't do every kind of move itself. For each
workload it either **runs the migration** or gives you a **manual step** where you do the move with other tools, and
then you approve it as done.

| Workload | Catalyst does it? | Agent or agentless? | How |
|---|---|---|---|
| File share (HotelDocs) → Azure Files | ✅ in the wave | **Agent-based**: a Storage Mover agent VM on the Hyper-V host | Storage Mover steps |
| SQL Server (HotelDb) → SQL Managed Instance | ✅ in the wave | No agent on the server: Azure Database Migration Service (offline backup/restore) | DMS steps |
| Server → Azure VM (hotel-legacy-phys) | ✅ in the wave | **Agent-based**: replication appliance + Mobility agent | Replication steps |
| Hyper-V VM → Azure VM (any nested server) | ✅ in the wave | **Agentless**: replication provider on the Hyper-V host ([06](06-lift-and-shift.md)) | Replication steps |
| PostgreSQL, Java/Tomcat, ASP.NET, WCF (to PaaS or containers) | ❌ *Other tools* | – | **You** migrate (Copilot modernization, `pg_dump`, IaC), then approve |

For *Other tools* workloads the execution plan has two extra steps:
1. a manual step **Acknowledge unsupported workloads…**;
2. an approval **Mark unsupported workloads as migrated outside the Execution Plan**, which you approve once the
   app runs in Azure.

**Wave status:** *Pending configuration* → (fill in **Configure parameters**) → *Not Started* → **Start execution** →
*In progress* → *Completed*.

Execution is **forward-only**:
- one run at a time per wave;
- a wave can only succeed once;
- **Retry** re-runs only the failed steps;
- nothing rolls back. Your rollback is the on-prem server, which keeps running until you sign the wave off.

![The four migration waves at a glance](images/wave-plan.png)

## Before the first wave (once)

| # | What | How |
|---|---|---|
| 1 | The Hyper-V host is running | The lab **auto-shuts down the host at 19:00 UTC**. Portal → `vm-<prefix>-hv` → **Start**, then wait ~5 minutes for the nested servers. `Deploy-WaveTargets.ps1` starts it for you |
| 2 | Catalyst project identity has the right roles | Open any wave → **Execution runs**. If a banner offers **Enable MSI**, click it: this grants *Azure Migrate Service Reader* + *Azure Migrate Execute Expert*. **Contributor** on the lab resource group is added by `Deploy-WaveTargets.ps1 -Wave 0` |
| 3 | You have a clone of the repo and the Azure CLI | `git clone https://github.com/babson44/ModernHotel-Catalyst-Lab` → `az login` (or Azure Cloud Shell → PowerShell) |

<a id="wave-0"></a>

## Wave 0 – Pilot (HotelDocs → Azure Files)

**Why first:** nothing depends on the file share, so it's a safe way to learn the whole execution flow.

**0.1 Create the targets** (about 5 minutes, plus 10–20 minutes for the agent VM if its image wasn't preloaded):

```powershell
./scripts/Deploy-WaveTargets.ps1 -Wave 0 -ResourceGroup <your-lab-rg>
```

It asks for the **lab password**, which it saves as the SMB credential in a small Key Vault. It creates:
- the storage account and the `hoteldocs` share;
- Storage Mover `smover-<prefix>`. It goes in **eastus2** if your region doesn't have Storage Mover; that's fine;
- the migration Key Vault `kv<prefix>mig…`;
- the agent VM **`sm-agent01`** on the Hyper-V host. Its IP (usually `192.168.10.10x`) is printed at the end.

At the end it prints a **values table**. Keep it open.

**0.2 Register the agent** (only you can do this, because it needs your interactive sign-in):

1. RDP to the Hyper-V host (Bastion) → open **PowerShell** → `ssh admin@<agent IP>` → type `yes` the first time.
   Lost the IP? On the host: `(Get-VMNetworkAdapter -VMName sm-agent01).IPAddresses` (use the IPv4 one; if there are two, either works).
2. The default password is `admin`. You must change it right away. **Write the new one down: it can't be recovered.**
3. In the menu choose **4) Register** and answer:

   | Prompt | Answer |
   |---|---|
   | Azure region | the *Storage Mover region* from the values table (e.g. `eastus2`) |
   | Private Link Scope | leave empty (Enter) |
   | Network checks | wait for them to pass |
   | Subscription ID / Resource group | yours |
   | Storage Mover name | `smover-<prefix>` |
   | Agent name | `sm-agent01` |
   | Sign in | open the URL it shows, enter the code, sign in with your Azure account |

4. Portal → **Storage Mover** `smover-<prefix>` → **Registered agents**: `sm-agent01` shows **Online** after a minute.

> An agent can't be re-registered after you unregister it. To start over, run
> `C:\Lab\scripts\New-StorageMoverAgent.ps1 -Remove` and then `New-StorageMoverAgent.ps1` on the host for a fresh one.

**0.3 Configure parameters:** Catalyst → **Execute → Waves** → `Wave0-Pilot` → **Configure parameters**. Use the values table:

| Step in the pane | Field | Value |
|---|---|---|
| 1 – Storage Mover | `agentNames` | `sm-agent01` |
| | `storageMoverArmId` | `/subscriptions/…/storageMovers/smover-<prefix>` (*storageMoverArmId* in the table) |
| 2 – Source readiness | Host / share | `hotel-files.modernhotel.lab` (or `192.168.10.16`) / `HotelDocs` |
| | Credentials | the two Key Vault secret URIs (`hotelfiles-smb-username`, `hotelfiles-smb-password`) |
| 3 – Target file share | Storage account / share | `st<prefix>files…` / `hoteldocs` (*Target storage account ID* in the table) |
| 5 – Migration job | Job name | e.g. `hoteldocs-pilot` |

📸 *Screenshot placeholder: Wave0-Pilot → Configure parameters (each step).*

> The pane is in preview, so field names can differ slightly. Match them by meaning. Exporting the parameters as JSON
> (**Export**), filling it in and importing it also works.

**0.4 Run it:** the wave turns **Not Started** → open its **Execution plan** tab → **Start execution**. Approve each
**approval** step after reading it. The Storage Mover job copies HotelDocs to the `hoteldocs` share.

**0.5 Check:** storage account → **File shares → hoteldocs**. The folders and files match `\\hotel-files\HotelDocs`.
In a real cutover you'd now point users' mapped drives at Azure Files. In the lab the source stays as it is.

<a id="wave-1"></a>

## Wave 1 – Loyalty (hotel-pg → PostgreSQL flexible server, hotel-java → Container Apps)

**Why together:** the loyalty app talks only to its own database (5432), so both cut over in one go.

**1.1 Create the targets:**

```powershell
./scripts/Deploy-WaveTargets.ps1 -Wave 1 -ResourceGroup <your-lab-rg>
```

This creates the container registry, the Container Apps environment and a PostgreSQL flexible server with a private
endpoint. The server's admin password is saved in the migration Key Vault (the script prints the command to read it).

**1.2 Configure parameters / start:** both workloads are *Other tools*, so there's little or nothing to fill in. Start
execution. The plan stops at **Acknowledge unsupported workloads**. Acknowledge it and do the move:

| Move | Guide | Shortcut |
|---|---|---|
| `loyalty` database → flexible server | [11](11-postgres-assessment.md) (`pg_dump` / `pg_restore` from the host) | – |
| Loyalty service → Container Apps | [10](10-java-to-aca.md) (Copilot modernization) | `./scripts/Deploy-ModernApps.ps1 -ResourceGroup <rg> -App loyalty` |

**1.3 Test**, then approve **Mark unsupported workloads as migrated outside the Execution Plan**. The wave completes.

<a id="wave-2"></a>

## Wave 2 – Core booking (hotel-sql → SQL MI, hotel-svc → AKS, hotel-web → App Service)

**Why together:** web → WCF → SQL are chatty. Moving only part of the chain would send every page over the
on-prem link.

**2.1 Create the targets** (the SQL MI takes **1–6 hours** the first time, so start this early):

```powershell
./scripts/Deploy-WaveTargets.ps1 -Wave 2 -ResourceGroup <your-lab-rg>
```

It creates:
- the SQL MI (you're its Entra admin), started in the background;
- a backup storage account with the `hoteldb-backups` container;
- Database Migration Service `dms-<prefix>`;
- AKS and App Service.

Check the SQL MI with the command it prints and wait for **Ready**.

**2.2 Back up HotelDb to the container:** [07 §C](07-sql-to-sqlmi.md).

**2.3 Configure parameters** for the SQL step:
- target SQL MI;
- Database Migration Service `dms-<prefix>`;
- backup location: storage account + `hoteldb-backups`;
- database `HotelDb`.

📸 *Screenshot placeholder: Wave2-CoreBooking → Configure parameters (SQL MI step).*

**2.4 Start execution.** DMS restores HotelDb to SQL MI (offline). In parallel, acknowledge the unsupported workloads
and modernize the apps:

| Move | Guide | Shortcut |
|---|---|---|
| hotel-web → App Service | [08](08-dotnet-to-appservice-copilot.md) (Copilot upgrade to .NET) | `./scripts/Deploy-ModernApps.ps1 -ResourceGroup <rg> -App web` |
| hotel-svc → AKS | [09](09-wcf-to-aks.md) | `./scripts/Deploy-ModernApps.ps1 -ResourceGroup <rg> -App api` |

**2.5** Recreate the app login and repoint the connection strings at SQL MI ([07 §E–F](07-sql-to-sqlmi.md)), test,
then approve the *migrated outside the Execution Plan* step.

<a id="wave-3"></a>

## Wave 3 – Rehost (hotel-legacy-phys → Azure VM, optional)

**Why:** this is the classic lift-and-shift, with replication, a target IP and post-migration scripts.

**3.1 Create the targets:**

```powershell
./scripts/Deploy-WaveTargets.ps1 -Wave 3 -ResourceGroup <your-lab-rg>
```

This creates the replication appliance VM (`10.10.3.4`) and starts `hotel-legacy-phys`. Then install and register the
appliance and add the server: [06b §B–D](06b-agent-based-physical.md).

**3.2 Configure parameters**, which set the replication settings:

| Setting | Lab value |
|---|---|
| Target resource group | your lab resource group |
| Virtual network / subnet | `vnet-lz-<prefix>` / `snet-migrated-vms` (10.20.1.0/24) |
| Test-migration subnet | `snet-test-migration` (10.20.2.0/24) |
| Target IP | static, e.g. `10.20.1.10`, or dynamic |
| VM size | e.g. `Standard_B2ms` |
| Disks | Standard SSD is enough for the lab |

**3.3 Post-migration script (optional):** add a **Custom script** step that runs on the **target VM** after the
*create VM* step:
1. Copy [`samples/post-migration/Invoke-PostMigrationChecks.ps1`](../samples/post-migration/Invoke-PostMigrationChecks.ps1)
   to the script store (`%ProgramData%\Microsoft Azure\ScriptStore\`).
2. Set the step's scope to the workload's target VM and make it **depend on** the step that creates the VM.

Exit code `0` = success.

**3.4 Start execution.** Replication starts and the plan pauses at the approval before cutover. Run a **test
migration** first ([06b §F](06b-agent-based-physical.md)), then approve the cutover.

📸 *Screenshot placeholder: Wave3-Rehost → Execution plan with the replication, approval and custom script steps.*

## After every wave: sign-off

1. Test the app in Azure (the URLs are in the script output and in [01c](01c-apps-and-access.md)).
2. Keep the on-prem server running for a few days. That's your rollback.
3. Then shut it down. In Catalyst the wave shows **Completed** and the workloads show as migrated.

## Cleanup

```powershell
./scripts/Deploy-WaveTargets.ps1 -Wave 2 -ResourceGroup <your-lab-rg> -Remove     # one wave
./scripts/Deploy-WaveTargets.ps1 -Wave All -ResourceGroup <your-lab-rg> -Remove   # everything, incl. registry + Key Vault
```

Deleting the whole lab resource group removes everything at once.

## Learn

- [Execute a migration wave](https://learn.microsoft.com/azure/migrate/configure-customize-wave?view=migrate)
- [Wave migrations overview](https://learn.microsoft.com/azure/migrate/wave-migrations-overview?view=migrate)
- [Azure Storage Mover agent deployment](https://learn.microsoft.com/azure/storage-mover/agent-deploy)
- [Register a Storage Mover agent](https://learn.microsoft.com/azure/storage-mover/agent-register)
- [SQL Server to SQL MI with DMS](https://learn.microsoft.com/data-migration/sql-server/managed-instance/database-migration-service)

<!-- journey:footer -->

---

**✅ Done when:** every wave shows **Completed** and each app answers from Azure.

| Previous | | Next |
|:---|:---:|---:|
| ⬅️ [05 – Wave planning](05-wave-planning.md) | 🗺️ [Journey](START-HERE.md) | [13 – Code insights and Modernize CLI](13-code-insights-modernize-cli.md) ➡️ |
<!-- /journey:footer -->
