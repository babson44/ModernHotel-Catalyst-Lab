# Start here: the lab journey

This is the **map of the whole lab** on one page. Pick a path, follow the stages in order, and use the
[checklist](#checklist) at the bottom to track where you are. Every other page links back here, and each page opens
with a small bar showing which stage you're in.

![The lab journey in 7 stages: prepare, deploy, discover, assess, plan waves, migrate and modernize, code at scale and AI, with time, who does the work and what you can do while you wait](images/lab-journey.png)

<a id="pick-your-path"></a>

## Pick your path

You don't have to do everything. Pick the path that matches what you want to show, then follow only its stages.

| Path | What you'll show | Stages | Hands-on | Elapsed | Needs the lab? |
|---|---|---|---|---|---|
| 🔍 **A. Discover and assess** | Inventory, dependency map, assessments, end-of-support business case | 1 → 4 | ~3 h | 1–2 days (discovery data builds up) | Yes |
| 🚚 **B. Full migration** | Path A, then a wave plan and four real waves: files, PostgreSQL + Java, SQL MI + AKS + App Service, rehost a server | 1 → 6 | ~1.5 days | 3–4 days | Yes |
| 🤖 **C. Copilot modernization** | GitHub Copilot upgrades the legacy .NET and Java code, following a company rulebook and custom skills | 7 (+ code parts of 08–10) | 1–5 h | same day | **No**: the code is in [`app/`](../app) |
| 🧠 **D. AI agent** | A Microsoft Foundry agent that books rooms through the modernized hotel API | 7 | ~1 h | same day | **No**: you can deploy `app/modern` on its own |

> [!TIP]
> **The usual full demo** is **A + C** while the lab boots and discovery collects data, then **B**, and **D** to
> finish. That's what the timeline below shows.

<a id="the-7-stages"></a>

## The 7 stages

| # | Stage | Guide | Who does it | Hands-on | Waiting time | Needed for |
|---|---|---|---|---|---|---|
| 1 | **Prepare** | [00 Prerequisites](00-prereqs.md) · [00b Regions and sizes](00b-regions-and-sizes.md) | 👤 You | 20–40 min | quota requests can take hours | A, B |
| 2 | **Deploy** | [01 Deploy](01-deploy.md) · explained in [01b](01b-what-happens-step-by-step.md) · URLs and sign-ins in [01c](01c-apps-and-access.md) | 👤 You click, ⚙️ Azure builds | 10 min | **2–3 h** bootstrap | A, B |
| 3 | **Discover** | [02 Appliance](02-discover-appliance.md) · optional: [03 Collector](03-discover-collector.md), [03b Import](03b-discover-import.md) | 👤 You, then ⚙️ the appliance | 30–45 min | servers in ~15 min, full data up to 24 h | A, B |
| 4 | **Assess** | [04 Assess and business case](04-assess-business-case.md) | 👤 You + Catalyst | 45–60 min | best after ≥ 1 day of data | A, B |
| 5 | **Plan waves** | [05 Wave planning](05-wave-planning.md) | 👤 You + Catalyst | 20–30 min | – | B |
| 6 | **Migrate and modernize** | [05b Wave runbook](05b-execute-waves.md), which sends you to the deep dives [06–12](#migration-docs) | 👤 You + Catalyst + Copilot | ~1.5 days | SQL MI 1–6 h, replication 1–3 h | B |
| 7 | **Code at scale and AI** | [13 Code insights and Modernize CLI](13-code-insights-modernize-cli.md) · [14 Foundry agent](14-ai-agent-foundry.md) | 👤 You + Copilot + Foundry | 1.5–2 h | – | C, D |

Something went wrong? [99 Troubleshooting](99-troubleshooting.md). Cost, what gets deployed, repository layout:
[Reference](reference.md).

<a id="while-you-wait"></a>

## What you can do while you wait

A lot of the lab's elapsed time is waiting: for the bootstrap, for discovery data, for SQL MI, or for replication. Use it.

![Timeline with three lanes: what Azure does automatically, what you do in the lab, and what you can do in parallel while you wait](images/parallel-work.png)

| While this runs… | It takes | Do this meanwhile |
|---|---|---|
| **Bootstrap** on the Hyper-V host (stage 2) | 2–3 h | Install the workstation tools and sign in to GitHub Copilot ([00 §5](00-prereqs.md#5-workstation-tools)) · start **path C**: the Copilot code upgrades in [08](08-dotnet-to-appservice-copilot.md), [09](09-wcf-to-aks.md), [10](10-java-to-aca.md) work on the source in `app/` · upload the sample files in [03b](03b-discover-import.md) (the Catalyst project exists ~20 min after you click deploy) · create the Foundry project for [14](14-ai-agent-foundry.md) · read [01b](01b-what-happens-step-by-step.md) |
| **Discovery data** filling in (stage 3) | hours, up to 1 day | [03 Collector](03-discover-collector.md) or [03b Import](03b-discover-import.md) · [13 Modernize CLI](13-code-insights-modernize-cli.md#part-2--modernize-cli) · keep going with path C |
| **SQL MI** being created (`Deploy-WaveTargets.ps1 -Wave 2`) | 1–6 h | Run **Wave 0** and **Wave 1** in [05b](05b-execute-waves.md) |
| **Initial replication** (Wave 3, or [06](06-lift-and-shift.md)) | 1–3 h | Finish the Wave 2 app moves ([08](08-dotnet-to-appservice-copilot.md), [09](09-wcf-to-aks.md)) · build the agent in [14](14-ai-agent-foundry.md) |
| **Overnight** | – | The host shuts down at **19:00 UTC**. Start `vm-<prefix>-hv` in the morning: the nested servers start and any unfinished setup resumes by itself |

> [!IMPORTANT]
> **Start SQL MI early.** As soon as your waves are committed (stage 5), run
> `./scripts/Deploy-WaveTargets.ps1 -Wave 2 -ResourceGroup <your-lab-rg>`, then do Waves 0 and 1 while it builds.

<a id="migration-docs"></a>

## How the migration guides fit together

Stage 6 has two kinds of page, and that is the most common source of confusion:

- **[05b – Wave runbook](05b-execute-waves.md)** is the **order of work**. You follow it wave by wave, the way a real
  migration project runs.
- **06–12 are deep dives**, one per workload. They explain *how* to move that workload. The runbook sends you to them at
  the right moment, so **don't read 06 → 12 in number order**.

| Wave | What moves | Deep dive | Who moves it | Fast shortcut |
|---|---|---|---|---|
| [Wave 0 – Pilot](05b-execute-waves.md#wave-0) | `hotel-files` → Azure Files | [12](12-files-to-azure-files.md) | Catalyst (Storage Mover) | – |
| [Wave 1 – Loyalty](05b-execute-waves.md#wave-1) | `hotel-pg` → PostgreSQL flexible server · `hotel-java` → Container Apps | [11](11-postgres-assessment.md) · [10](10-java-to-aca.md) | You + Copilot | `Deploy-ModernApps.ps1 -App loyalty` |
| [Wave 2 – Core booking](05b-execute-waves.md#wave-2) | `hotel-sql` → SQL MI · `hotel-svc` → AKS · `hotel-web` → App Service | [07](07-sql-to-sqlmi.md) · [09](09-wcf-to-aks.md) · [08](08-dotnet-to-appservice-copilot.md) | Catalyst (DMS) + you with Copilot | `Deploy-ModernApps.ps1 -App api` / `-App web` |
| [Wave 3 – Rehost](05b-execute-waves.md#wave-3) | `hotel-legacy-phys` → Azure VM (agent-based) | [06b](06b-agent-based-physical.md) | Catalyst (replication) | – |
| Any wave (alternative) | any nested Hyper-V server → Azure VM (agentless) | [06](06-lift-and-shift.md) | Catalyst (replication) | – |

![The four migration waves: what moves, how it moves, who moves it, and the command that creates each wave's targets](images/wave-plan.png)

## How every guide is laid out

Every guide follows the same pattern, so you always know where you are:

1. **Journey bar** at the top: the 7 stages, with the current one in **bold**.
2. **At a glance** table: stage, which paths need it, who does the work, and what you can do in parallel.
3. **Goal / Time** box, then *Feature status* (GA or preview), *Prerequisites*, *Steps*, *Cleanup*, *Learn*.
4. **✅ Done when** at the bottom, so you know you can move on, then **Previous · Journey · Next** links.

<a id="checklist"></a>

## Checklist

Everything not on this list is automated. These steps need a person: an Azure or GitHub sign-in, or a key the portal
generates. Copy it into an issue or a notebook and tick as you go.

**Password everywhere:** `labadmin` + the password you chose at deployment. It's in Key Vault secret
`lab-admin-password`; recover it with `./scripts/Get-LabPassword.ps1 -ResourceGroup <rg>`.

### 1. Prepare

- [ ] Enable **Azure Copilot** for the tenant (needed for the Catalyst agent): [Manage access](https://learn.microsoft.com/azure/copilot/manage-access) · [00](00-prereqs.md)
- [ ] Preflight **Step 0.1**: `pwsh ./scripts/Test-LabPrerequisites.ps1 -FindRegion` · [README Step 0](../README.md#0-run-the-preflight-about-5-minutes-do-not-skip)
- [ ] Preflight **Step 0.2**: `pwsh ./scripts/Test-LabPrerequisites.ps1 -Fix -Location YOUR_REGION` until it prints **READY** · [00b](00b-regions-and-sizes.md)
- [ ] Choose an admin password (12+ characters) and **write it down**

### 2. Deploy

- [ ] Click **Deploy to Azure** (or `azd up`) with the region and sizes from READY · [01](01-deploy.md)
- [ ] Wait for `C:\Lab\LAB-STATUS.md` on the host to show every phase done · [01b §F](01b-what-happens-step-by-step.md#f-how-you-know-its-100-done)

### 3. Discover

- [ ] Generate the **project key** (Catalyst → Discover → Yes, with Hyper-V) · [02 §A](02-discover-appliance.md#a-generate-the-project-key-azure-portal)
- [ ] Appliance first start: licence + Administrator password (Hyper-V Manager → `azmigrate-appliance`) · [02 §B](02-discover-appliance.md#b-finish-the-appliance-oobe)
- [ ] Paste the project key and do the **device-code sign-in** at `https://192.168.10.20:44368` · [02 §C](02-discover-appliance.md#c-register-the-appliance)
- [ ] Add the Hyper-V host **192.168.10.1** credentials · [02 §D](02-discover-appliance.md#d-add-the-hyper-v-host)
- [ ] Add guest credentials (`winguests`, `linuxguests`, `pgauth` = `catalyst_discovery`) and start discovery · [02 §E](02-discover-appliance.md#e-add-guest-credentials-software-inventory-sql-web-apps-dependencies)
- [ ] *Optional:* Collector on the host → export ZIP → import into a **new** project · [03](03-discover-collector.md)
- [ ] *Optional:* upload the sample import files (CSV / RVTools / CMDB + context) · [03b](03b-discover-import.md)

### 4. Assess

- [ ] Create the application **`GrandAzureHotel`**, one **assessment** and the **business case** · [04](04-assess-business-case.md)

### 5. Plan waves *(path B)*

- [ ] Commit the **wave plan** (Wave0-Pilot … Wave3-Rehost) · [05](05-wave-planning.md)
- [ ] Start the Wave 2 targets now (**SQL MI takes 1–6 h**) · [05b Wave 2](05b-execute-waves.md#wave-2)

### 6. Migrate and modernize *(path B)*

- [ ] **Wave 0:** `Deploy-WaveTargets.ps1 -Wave 0` → register the **Storage Mover agent** (`ssh admin@<agent IP>` → change password → **4) Register**) → Configure parameters → Start execution · [05b Wave 0](05b-execute-waves.md#wave-0) · [12 §D](12-files-to-azure-files.md#d-register-the-agent)
- [ ] **Wave 1:** targets → acknowledge → move PostgreSQL and the loyalty app → approve · [05b Wave 1](05b-execute-waves.md#wave-1)
- [ ] **Wave 2:** back up HotelDb → Configure parameters (SQL MI, DMS) → Start execution → move web + WCF → recreate the `hotel_app` login and update connection strings · [05b Wave 2](05b-execute-waves.md#wave-2) · [07](07-sql-to-sqlmi.md)
- [ ] **Wave 3:** replication appliance (`DRInstaller.ps1` + appliance key) → add `hotel-legacy-phys` → Mobility service → test migration → cutover · [05b Wave 3](05b-execute-waves.md#wave-3) · [06b](06b-agent-based-physical.md)
- [ ] *Optional:* agentless rehost: download the replication **key file** → `Register-ReplicationProvider.ps1 -KeyFilePath` → *Finalize registration* · [06 §A–B](06-lift-and-shift.md#a-one-time-setup-create-the-replication-resources-portal)

### 7. Code at scale and AI *(paths C, D)*

- [ ] Sign in to **GitHub Copilot** in VS Code and install **GitHub Copilot modernization** · [08](08-dotnet-to-appservice-copilot.md)
- [ ] **Code insights:** create the GitHub connection in Catalyst · [13 Part 1](13-code-insights-modernize-cli.md#part-1--code-insights-in-catalyst)
- [ ] **Modernize CLI:** `gh auth login` (gh ≥ 2.45), set `portfolio_url`, `modernize rulebook create` · [13 Part 2](13-code-insights-modernize-cli.md#part-2--modernize-cli)
- [ ] Foundry project + model deployment + Entra auth on the API + the *Grand Azure Concierge* agent · [14](14-ai-agent-foundry.md)

### End of day / end of lab

- [ ] Delete targets you no longer need (SQL MI first, then AKS, App Service Pv4, PostgreSQL…): `Deploy-WaveTargets.ps1 -Wave <n> -Remove`
- [ ] Run `Stop-Lab.ps1`, or let auto-shutdown (19:00 UTC) stop the host
- [ ] Finished for good: disable replication, `azd down --purge` (or delete the resource group), delete the appliance Entra apps · [99](99-troubleshooting.md#cost-cleanup)
