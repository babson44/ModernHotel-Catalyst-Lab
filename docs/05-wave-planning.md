# 05 – Wave planning (Preview)

<!-- journey:header -->
<sub>🗺️ [Journey](START-HERE.md) › [1 Prepare](00-prereqs.md) › [2 Deploy](01-deploy.md) › [3 Discover](02-discover-appliance.md) › [4 Assess](04-assess-business-case.md) › **5 Plan waves** › [6 Migrate](05b-execute-waves.md) › [7 Code and AI](13-code-insights-modernize-cli.md)</sub>

| Stage | Needed for | Who | ⏳ Meanwhile you can |
|---|---|---|---|
| **5 Plan waves** | 🟢 Required · path B | 👤 You + Catalyst | Once committed, start the Wave 2 targets: SQL MI takes 1–6 h |
<!-- /journey:header -->

> **Goal:** use the new **wave plan** experience in Azure Catalyst to sequence the Grand Azure Hotel migration so dependencies move together, then commit the waves.
> **Time:** 20–30 min.
> **Product:** Azure Catalyst (formerly Azure Migrate).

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

A real migration never moves everything at once. You group workloads that **talk to each other a lot** (so a database
and its apps don't end up split across the on-prem link), start with the **lowest-risk** group as a pilot, do **one
cutover per wave**, and keep the on-prem servers as the rollback until the wave is signed off. The lab uses
**app-centric waves**, built from the dependency map you saw in [02](02-discover-appliance.md):

![The four migration waves: what moves, how it moves, who moves it, and the command that creates each wave's Azure targets](images/wave-plan.png)

<details><summary>Same waves as a simple text diagram</summary>

```mermaid
flowchart LR
  subgraph W0["Wave 0 – Pilot"]
    F[hotel-files<br/>SMB → Azure Files]
  end
  subgraph W1["Wave 1 – Loyalty"]
    P[hotel-pg<br/>PostgreSQL → Flexible server]
    J[hotel-java<br/>Tomcat → Container Apps]
  end
  subgraph W2["Wave 2 – Core booking"]
    S[hotel-sql<br/>SQL 2016 → SQL MI]
    SVC[hotel-svc<br/>WCF → AKS]
    WEB[hotel-web<br/>ASP.NET → App Service]
  end
  subgraph W3["Wave 3 – Rehost (optional)"]
    PH[hotel-legacy-phys<br/>agent-based → Azure VM]
  end
  W0 --> W1 --> W2 --> W3
  J -. 5432 .-> P
  WEB -. 80 .-> SVC
  SVC -. 1433 .-> S
  WEB -. 1433 .-> S
```

</details>

| Wave | Workloads | Why together / why this order | Who does the move | Azure targets |
|---|---|---|---|---|
| `Wave0-Pilot` | hotel-files + HotelDocs | No inbound dependencies, nothing breaks if it goes wrong: a safe first run of the whole Catalyst execution flow | **Catalyst** (Storage Mover steps in the wave) | `Deploy-WaveTargets.ps1 -Wave 0` |
| `Wave1-Loyalty` | hotel-pg + 5432, hotel-java + loyalty | The loyalty app only talks to its own database (5432), so both move in one cutover | **You**, outside the plan: [11](11-postgres-assessment.md) + [10](10-java-to-aca.md), then approve in the wave | `-Wave 1` |
| `Wave2-CoreBooking` | hotel-sql + MSSQLSERVER, hotel-svc, hotel-web | Web → WCF → SQL are chatty (1433 + 80). Splitting them over the hybrid link would make every page slow, so they cut over together | **Catalyst** for SQL → SQL MI (DMS), **you** for web and WCF ([08](08-dotnet-to-appservice-copilot.md), [09](09-wcf-to-aks.md)) | `-Wave 2` |
| `Wave3-Rehost` | hotel-legacy-phys | Shows the classic lift-and-shift: replication, target IP, post-migration scripts | **Catalyst** (agent-based replication) | `-Wave 3` |

> **Already split into the older 3 waves** (`Wave0-FilesPG`, `Wave1-SQLMI`, `Wave2-Modernize`)? That works too: every
> workload still has the same target and the same guide. You just cut over the loyalty database and its app in
> different waves. [05b](05b-execute-waves.md) covers both.

**Create the Azure targets just before each wave, not all at once** (SQL MI alone is about $750/month). From a clone of
the repo, signed in with `az login`:

```powershell
./scripts/Deploy-WaveTargets.ps1 -Wave 0 -ResourceGroup <your-lab-rg>      # then 1, 2, 3 when you get there
./scripts/Deploy-WaveTargets.ps1 -Wave 2 -ResourceGroup <your-lab-rg> -Remove   # delete a wave's targets when done
```

The script shows the cost and asks before it creates anything. It then prints the values you paste into the wave's
**Configure parameters** and the next guide.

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

> **Other way in:** **Plan → Wave plan**, then choose the assessment in **Planning based on assessment** and the path in **Selected path**. These two pickers only appear **after at least one wave plan has been generated**. On a brand-new project, generate it from the assessment card first (A2), and the Wave plan tab works from then on. If you land on a page called **Create Wave** with *Add applications / Add workloads* and no assessment picker, you're on **Execute → Waves → Create wave**, which is the manual builder. See [§C option 2](#option-2-build-the-four-waves-by-hand-execute--waves--create-wave--from-inventory).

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
| `hotel-files` + `HotelDocs` (file share) | `Wave0-Pilot` |
| `hotel-pg` + `hotel-pg:5432` (PostgreSQL), `hotel-java` + `loyalty` | `Wave1-Loyalty` |
| `hotel-sql` + `MSSQLSERVER` (SQL instance), `hotel-svc` + `Default Web Site`, `hotel-web` + `Default Web Site` | `Wave2-CoreBooking` |
| anything left over (e.g. `hotel-legacy-phys` once discovered in [06b](06b-agent-based-physical.md)) | `Wave3-Rehost` |

These 12 rows are the 6 servers plus their 6 child workloads: 1 file share, 1 PostgreSQL instance, 1 SQL instance and 3 web apps.

**C3.** Save it **as CSV (UTF-8)**. If Excel asks, choose *Keep current format*. Back in **Configure waves** → **File source** → pick the file → **Validate file**. Keep the pane open until validation finishes. If it fails, download the error file, fix the CSV, and validate again.

**C4.** **Save configurations** → wait a few minutes → **Refresh**. You should now see **3 waves** (`Wave0-Pilot`, `Wave1-Loyalty`, `Wave2-CoreBooking`). `Wave3-Rehost` gets added later, once `hotel-legacy-phys` is discovered.
- Expect a new risk saying the *"same application in the same wave"* condition is broken. That's intended: you split the application on purpose.
- Risk 02 should go away, because `Wave0-Pilot` is now a low-risk pilot.
- If Catalyst merges them back into one wave, the *Keep workloads with the same Application ID together* rule and the 15-workload minimum are winning. Fix it in the rules file:
  1. **Configure ▾ → Wave plan → Export**.
  2. Set *Typical workloads per wave* to `1-6` and delete condition 1.
  3. Import and save, then re-import your CSV.

> ⚠️ **Regenerate** throws away imported edits. Do **Download** first if you want to keep them.

#### Option 2: build the four waves by hand (Execute → Waves → Create wave → From inventory)

Use this if you don't want a CSV round trip. You lose the wave plan's risk report.

1. **Execute → Waves → Create wave ▾ → From inventory**. (*From wave plan* just commits proposed waves, which is the same as §D.) Name `Wave0-Pilot`, pick a start date.
2. Click **Add workloads**, **not** *Add applications*. *Add applications* puts all 12 hotel workloads in this one wave, which is what the screen shows as *"1 applications (with 12 workloads) selected"*. If you already added the application, click the 🗑️ next to *1 application(s) selected* first.
3. On **Select workloads**, tick `hotel-files` and `HotelDocs` → **Add workloads** → **Create wave**.
   - Rows without a checkbox are **already in another wave**. Delete that wave first, as described in the warning above.
   - Don't add `azmigrate-appliance`. It's the Catalyst appliance itself, not a hotel workload.
4. Repeat for `Wave1-Loyalty`, `Wave2-CoreBooking` and `Wave3-Rehost` with the workloads in the table above. A workload can only be in one wave.

Manually created waves skip §D: they appear directly under **Execute → Waves**.

### D. Commit (option 1 only)

**D1.** On the wave plan page, select **Review and commit waves** → tick the waves in the recommended order (start with `Wave0-Pilot`) → commit.

**D2.** **Refresh**: the committed waves show **Committed**. Open **Execute → Waves** and they're listed there.

> You can commit one wave at a time. For the lab, committing all three is fine: committing **doesn't start any migration**.
>
> - A risk such as *"GrandAzureHotel spans Wave0-Pilot, Wave1-Loyalty and Wave2-CoreBooking"* is expected, because you split the app on purpose.
> - Once committed, a wave is no longer changed by **Regenerate**. If you'd like dependency data to influence the later waves, commit only `Wave0-Pilot` now and commit the rest after regenerating.

### E. Run the waves

Committing doesn't migrate anything. Each committed wave starts as **Pending configuration**. Running it (targets,
Configure parameters, approvals, the work you do outside the plan) is covered step by step in
**[05b – Execute the waves](05b-execute-waves.md)**.

## Expected result

- A wave plan for `asmtgrandazurehotel` (PaaS preferred) split into the app-centric waves, committed and listed under **Execute → Waves** as *Pending configuration*.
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

<!-- journey:footer -->

---

**✅ Done when:** four waves are committed (Wave0-Pilot … Wave3-Rehost) and show **Pending configuration**.

| Previous | | Next |
|:---|:---:|---:|
| ⬅️ [04 – Assess](04-assess-business-case.md) | 🗺️ [Journey](START-HERE.md) | [05b – Wave runbook](05b-execute-waves.md) ➡️ |
<!-- /journey:footer -->
