# 05 – Wave planning (Preview)

> **Goal:** use the new **wave plan** experience in Azure Catalyst to sequence the Grand Azure Hotel migration so dependencies move together, then commit the waves.
> **Time:** 20–30 min.
> **Product:** Azure Catalyst (formerly Azure Migrate).

| ← Prev | [04 – Assess](04-assess-business-case.md) | Next → | [06 – Lift & shift](06-lift-and-shift.md) |
|---|---|---|---|

## Feature status

| Capability | Status |
|---|---|
| Wave plan (recommendations, risks, *Review and commit waves*) | **Preview** – Learn: *Configure a wave plan in Azure Catalyst* |
| Executing a wave (Execute → Waves → Execution plan) | **Preview** – servers, SQL MI (DMS) and file shares run for real; other workloads become manual acknowledgement steps |
| SQL → SQL MI execution from Catalyst | Verify in portal (fallback: Azure DMS – [07](07-sql-to-sqlmi.md)) |

## Prerequisites

- Discovery with **dependency analysis** ([02](02-discover-appliance.md)) and assessments ([04](04-assess-business-case.md)).
- Role able to plan (Azure Migrate Owner or the *Decide and Plan* expert role).

## Target waves for the lab

```mermaid
flowchart LR
  subgraph W0["Wave 0 – low risk"]
    F[hotel-files<br/>SMB → Azure Files]
    P[hotel-pg<br/>PostgreSQL → Flexible server]
  end
  subgraph W1["Wave 1 – data"]
    S[hotel-sql<br/>SQL 2016 → SQL MI]
  end
  subgraph W2["Wave 2 – modernize apps"]
    WEB[hotel-web → App Service]
    SVC[hotel-svc → AKS]
    J[hotel-java → Container Apps]
  end
  subgraph W3["Wave 3 – rehost rest"]
    R[remaining VMs<br/>Hyper-V → Azure VM]
    PH[hotel-legacy-phys<br/>agent-based]
  end
  W0 --> W1 --> W2 --> W3
  P -. 5432 .-> J
  S -. 1433 .-> WEB
  S -. 1433 .-> SVC
  SVC -. 80 .-> WEB
```

| Wave | Workloads | Why this order | Doc |
|---|---|---|---|
| 0 | hotel-files, hotel-pg | Few inbound dependencies; quick wins | [12](12-files-to-azure-files.md), [11](11-postgres-assessment.md) |
| 1 | hotel-sql → SQL MI | Web + WCF depend on it; out of support | [07](07-sql-to-sqlmi.md) |
| 2 | hotel-web, hotel-svc, hotel-java | PaaS targets need modernized code + data already in Azure | [08](08-dotnet-to-appservice-copilot.md), [09](09-wcf-to-aks.md), [10](10-java-to-aca.md) |
| 3 | Anything not modernized + `hotel-legacy-phys` | Rehost safety net | [06](06-lift-and-shift.md), [06b](06b-agent-based-physical.md) |

## Steps

> **Where things are in Catalyst. Three pages look alike:**
>
> | Page | What it does | Asks for an assessment? |
> |---|---|---|
> | **Wave plan** (from the assessment, or **Plan → Wave plan**) | Catalyst *recommends* waves from the assessment, dependencies and risks. You edit and commit them. | ✅ Yes, it's built from one assessment + one path |
> | **Execute → Waves → Create wave** (*"Create Wave – From all inventory"*) | You build **one** wave by hand: name, start date, **Add applications / Add workloads** | ❌ No |
> | **Execute → Waves** (list) | Where committed waves live and where you *run* them | – |
>
> Committing a plan does **not** start any migration.

### A. Generate the wave plan

The easiest way in is from the assessment you built in [04](04-assess-business-case.md):

**A1.** **Plan → Assessments** → open **`asmtgrandazurehotel`**.

**A2.** The page shows one card per **path**: **PaaS preferred** (selected and recommended), **PaaS only** and **Lift and shift to Azure**.
- A card showing **View wave plan** already has a plan. Catalyst generates it automatically for the selected path, and usually for Lift and shift too.
- A card showing **Generate wave plan** doesn't have one yet. Click it; for this small lab it's done in under a minute, and the button turns into **View wave plan**.

**A3.** On the **PaaS preferred** card, click **View wave plan**. The page title is **`WavePlan_asmtgrandazurehotel_PaaSPreferred`**.

> **Other way in:** **Plan → Wave plan**, then choose the assessment in **Planning based on assessment** and the path in **Selected path**. These two pickers only appear **after at least one wave plan has been generated**. On a brand-new project, generate it from the assessment card first (A2), and the Wave plan tab works from then on. If you land on a page called **Create Wave** with *Add applications / Add workloads* and no assessment picker, you're on **Execute → Waves → Create wave**, which is the manual builder. See [§C option 2](#option-2-build-the-four-waves-by-hand-execute--waves--create-wave).

### B. Read Catalyst's recommendation

What you'll see for the hotel on day 1:

| Section | Lab result | What it means |
|---|---|---|
| **Waves / Applications / Workloads / Risk** | **1** wave, **1** application, **12** workloads, **2** risks | The 6 servers plus their SQL instance and database, PostgreSQL instance, and the IIS/Tomcat web apps |
| **Waves** table | `Wave1`, *Proposed*, est. monthly cost ≈ $3.2k | Everything is in one wave. The cost excludes the Platform Landing Zone and networking, which are listed separately underneath |
| **Wave plan reasoning** | *Each application's workloads are kept in a single wave* | You grouped the whole hotel into **one application** (`GrandAzureHotel`) in [04 §B](04-assess-business-case.md). The rule **"All components of the same application must migrate together"** (Appendix → Conditions, *Fulfilled*) therefore keeps all 12 workloads together, and 12 is well under the *15–50 workloads per wave* default |
| **Cross wave dependencies** | *None of the 6 servers have dependency data* | Dependency data uploads every 6 h and needs real traffic ([02 §F](02-discover-appliance.md#f-verify-in-the-portal)). Regenerate tomorrow |
| **Risk 01 (Medium)** | Missing dependency data, and **3 workloads have no environment** (e.g. *Default Web Site*, *loyalty*) | Fix: wait for dependency data, and tag those workloads **Environment = Production** in the inventory (*Discover → All inventory* → select → **Tags**). Then **Regenerate** |
| **Risk 02 (High)** | A business-critical application is in the first and only wave, so nothing de-risks it | That's the reason the lab splits the hotel into 4 waves ([§C](#c-split-the-hotel-into-the-four-lab-waves)) |
| **Appendix → Workload and wave details** | `Waves_Wave_Plan.csv`, `Inventory_wave_mapping_Wave_Plan.csv` | You get these with **Download** (a ZIP that also has Markdown reports, handy to paste into Copilot) |

> **Demo tip:** "One wave, two risks" is a good talking point. It shows Catalyst respects the application boundary you defined, and its risks tell you exactly what to improve: dependency data, environment tags, and a pilot wave.

Optional: ask the Catalyst agent *"Why is everything in one wave and how do I reduce risk 02?"*

### C. Split the hotel into the four lab waves

Pick **one** option, and do it **before** you commit anything.

> ⚠️ **Don't commit the default 1-wave plan first.** If you click **Review and commit waves** on the unsplit plan, `Wave1` (all 12 workloads) moves to **Execute → Waves** as *Pending configuration*. A workload can belong to **only one wave**, so after that:
> - the wave plan can't change those workloads (*"Wave1 was already committed, so its workloads stayed where they were"*);
> - **Create wave → From inventory → Add workloads** shows **no checkbox** next to any hotel workload. Only things not in a wave can be ticked, such as `azmigrate-appliance`.
>
> **Already did it? Undo it:** **Execute → Waves** → tick `Wave1` → **Delete wave** → confirm. Nothing has run yet, so nothing is lost. Then go to **Plan → Wave plan** → **Regenerate** → **Refresh**, and continue with option 1 or 2 below.

#### Option 1: edit the wave plan (recommended, keeps Catalyst's risk analysis)

**The Configure ▾ menu has two options. Use *Waves* here:**

| Configure ▾ option | File you export | What it changes | Use it for |
|---|---|---|---|
| **Wave plan** | `WavePlan-Config_Wave_Plan.md` (Markdown) | The **rules** Catalyst plans with: *Typical workloads per wave* (default 15–50) and the conditions in plain English (default: keep each application together, keep containers with the same target together, DevTest before Production, Production and DevTest in separate waves) | Changing *how* Catalyst decides. Catalyst then re-plans on its own |
| **Waves** | `Inventory_wave_mapping_Wave_Plan.csv` | **Which wave each workload is in** | Putting workloads exactly where you want them ✅ |

**C1.** On the wave plan page, select **Configure ▾** → **Waves** → **Export file**. This gives you the inventory-to-wave mapping CSV for *this* assessment and path.

**C2.** Open it in Excel. There's **one row per workload** (12 rows). Change **only column H, `Wave`**: type the wave **name** you want (text, not a number). A name that doesn't exist yet becomes a new proposed wave. Don't add or delete rows, and don't touch *Wave Status*, *Id* or the headers.

| Workloads (rows) | `Wave` value |
|---|---|
| `hotel-files` + `HotelDocs` (file share), `hotel-pg` + `hotel-pg:5432` (PostgreSQL) | `Wave0-FilesPG` |
| `hotel-sql` + `MSSQLSERVER` (SQL instance) | `Wave1-SQLMI` |
| `hotel-web` + `Default Web Site`, `hotel-svc` + `Default Web Site`, `hotel-java` + `loyalty` | `Wave2-Modernize` |
| anything left over (e.g. `hotel-legacy-phys` once discovered in [06b](06b-agent-based-physical.md)) | `Wave3-Rehost` |

These 12 rows are the 6 servers plus their 6 child workloads: 1 file share, 1 PostgreSQL instance, 1 SQL instance and 3 web apps.

**C3.** Save it **as CSV (UTF-8)**. If Excel asks, choose *Keep current format*. Back in **Configure waves** → **File source** → pick the file → **Validate file**. Keep the pane open until validation finishes. If it fails, download the error file, fix the CSV, and validate again.

**C4.** **Save configurations** → wait a few minutes → **Refresh**. You should now see **3 waves**. `Wave3-Rehost` gets added later, once `hotel-legacy-phys` is discovered.
- Expect a new risk saying the *"same application in the same wave"* condition is broken. That's intended: you split the application on purpose.
- Risk 02 should go away, because Wave0 is now a low-risk pilot.
- If Catalyst merges them back into one wave, the *Keep workloads with the same Application ID together* rule and the 15-workload minimum are winning. Fix it in the rules file:
  1. **Configure ▾ → Wave plan → Export**.
  2. Set *Typical workloads per wave* to `1-6` and delete condition 1.
  3. Import and save, then re-import your CSV.

> ⚠️ **Regenerate** throws away imported edits. Do **Download** first if you want to keep them.

#### Option 2: build the four waves by hand (Execute → Waves → Create wave → From inventory)

Use this if you don't want a CSV round trip. You lose the wave plan's risk report.

1. **Execute → Waves → Create wave ▾ → From inventory**. (*From wave plan* just commits proposed waves, which is the same as §D.) Name `Wave0-FilesPG`, pick a start date.
2. Click **Add workloads**, **not** *Add applications*. *Add applications* puts all 12 hotel workloads in this one wave, which is what the screen shows as *"1 applications (with 12 workloads) selected"*. If you already added the application, click the 🗑️ next to *1 application(s) selected* first.
3. On **Select workloads**, tick `hotel-files`, `HotelDocs`, `hotel-pg` and `hotel-pg:5432` → **Add workloads** → **Create wave**.
   - Rows without a checkbox are **already in another wave**. Delete that wave first, as described in the warning above.
   - Don't add `azmigrate-appliance`. It's the Catalyst appliance itself, not a hotel workload.
4. Repeat for `Wave1-SQLMI`, `Wave2-Modernize` and `Wave3-Rehost` with the workloads in the table above. A workload can only be in one wave.

Manually created waves skip §D: they appear directly under **Execute → Waves**.

### D. Commit (option 1 only)

**D1.** On the wave plan page, select **Review and commit waves** → tick the waves in the recommended order (start with `Wave0-FilesPG`) → commit.

**D2.** **Refresh**: the committed waves show **Committed**. Open **Execute → Waves** and they're listed there.

> You can commit one wave at a time. For the lab, committing all three is fine: committing **doesn't start any migration**.
> - A risk such as *"GrandAzureHotel spans Wave0-FilesPG, Wave1-SQLMI and Wave2-Modernize"* is expected, because you split the app on purpose.
> - Once committed, a wave is no longer changed by **Regenerate**. If you'd like dependency data to influence the later waves, commit only `Wave0-FilesPG` now and commit the rest after regenerating.

### E. Run a wave (Execute → Waves) – optional

You can drive the migrations from the wave or directly from [06](06-lift-and-shift.md) and [06b](06b-agent-based-physical.md). Both use the same replication engine.

**Before you click Start execution** (Learn: *Execute a migration wave*):

| Check | Where |
|---|---|
| The wave's status is **Not Started**, not *Pending configuration* | Execute → Waves |
| You have **Azure Migrate Owner** or **Azure Migrate Execute Expert** on the project | Project → Access control (IAM) |
| The **project's managed identity** has **Azure Migrate Execute Expert** + **Contributor** on the Catalyst resource group **and** on the target subscription | Resource group / subscription → Access control (IAM) → Role assignments |
| The tooling for each migration method is ready: the Hyper-V replication provider ([06 §A–B](06-lift-and-shift.md)), DMS for SQL MI ([07](07-sql-to-sqlmi.md)), Storage Mover for files ([12](12-files-to-azure-files.md)) | Docs 06, 07 and 12 |
| The **Platform Landing Zone** that the wave plan says must exist before any wave | Plan → Application design |

> Execution is **forward-only**: no step can be skipped and nothing rolls back. Start with `Wave0-FilesPG`, the low-risk pilot, and review every **approval** step before you approve it.

**E1.** Open the wave (e.g. **Wave3-Rehost**) → **Overview**. Use **Add** → **Applications** or **Workloads** if anything is missing. For waves you built by hand (§C option 2), use **Configure settings** → **Configure workload settings** to set each workload's target service and migration method (Export file → edit the CSV → Validate → Save settings).

**E2.** Open the **Execution plan** tab. Waves committed from a wave plan already have one, because it's generated automatically. Otherwise select **Generate execution plan**, or **Regenerate plan** if a banner says it's out of date. You'll see ordered steps with **Depends on** links and **approval** steps.

**E3.** Review the steps, then **Start**. What each workload type gets:

| Workload type | What the execution plan does |
|---|---|
| Hyper-V VM → Azure VM (agentless) | Real replication + migration steps (needs the provider from [06 §A–B](06-lift-and-shift.md)) |
| Any server → Azure VM (agent-based) | Real steps through the replication appliance ([06b](06b-agent-based-physical.md)) |
| File shares → Azure Files | Storage Mover steps ([12](12-files-to-azure-files.md)) |
| SQL Server DBs → SQL MI | DMS offline migration steps ([07](07-sql-to-sqlmi.md)) |
| **Web apps, PostgreSQL, anything else** | A **manual acknowledgement** step + **approval**. You do the work outside Catalyst (GitHub Copilot modernization + IaC in [08](08-dotnet-to-appservice-copilot.md)–[11](11-postgres-assessment.md)) and then tick it done. |

> ⚠️ After a wave run completes, the wave is **locked**. **Pause** and **Cancel** stop further steps, but they **don't roll back** what already ran. For a reusable demo, start only a test wave (e.g. hotel-files) and keep the rest planned.

📸 *Screenshot placeholder: Execute → Waves → execution plan with steps and approvals.*

## Expected result

- A wave plan for `asmtgrandazurehotel` (PaaS preferred) split into four waves, committed and listed under **Execute → Waves**.
- Each wave can generate an execution plan: real migration steps for servers, SQL MI and file shares, and acknowledgement steps for app workloads.

## Notes

- Committed waves set the order you follow in docs 06–12. In a live demo, you can run them in any order; each scenario in the lab is independent.
- Catalyst **executes** server, SQL MI and file-share moves. Web, AKS, ACA and PostgreSQL moves are **assessed and planned** in Catalyst, then **executed** with GitHub Copilot modernization + IaC.
## Cleanup

No cost.

## Learn

- [Wave migrations overview](https://learn.microsoft.com/azure/migrate/wave-migrations-overview?view=migrate)
- [Configure a wave plan](https://learn.microsoft.com/azure/migrate/how-to-configure-wave-plan?view=migrate)
- [Wave plan overview](https://learn.microsoft.com/azure/migrate/wave-plan-overview?view=migrate)
- [Configure and customize a wave (execution)](https://learn.microsoft.com/azure/migrate/configure-customize-wave?view=migrate)
- [Dependency analysis](https://learn.microsoft.com/azure/migrate/concepts-dependency-visualization)
