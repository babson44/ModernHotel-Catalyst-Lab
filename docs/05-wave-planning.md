# 05 – Wave planning (Preview)

> **Goal:** use the new **wave plan** experience in Azure Catalyst to sequence the Grand Azure Hotel migration so dependencies move together, then commit the waves.
> **Time:** 20–30 min.
> **Product:** Azure Catalyst (formerly Azure Migrate).

| ← Prev | [04 – Assess](04-assess-business-case.md) | Next → | [06 – Lift & shift](06-lift-and-shift.md) |
|---|---|---|---|

## Feature status

| Capability | Status |
|---|---|
| Wave plan (recommendations, risks, *Review and commit waves*) | **Preview** – Learn: *Configure a wave plan in Azure Catalyst (preview)* |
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

> **Where things are in Catalyst:**
> - **Plan → Wave plan** is where you *design* the waves.
> - **Execute → Waves** is where you *run* them.
>
> Committing a plan does **not** start any migration.

### A. Generate the wave plan (Plan → Wave plan)

**A1.** In the left menu, select **Plan → Wave plan**.

**A2. Planning based on** → choose the assessment **`asmtgrandazurehotel`** from [04](04-assess-business-case.md).

**A3. Selected path** → **PaaS preferred** to match this lab's modernization story, or **Lift and shift** for a rehost-only demo.

**A4.** Generate the plan. It takes about 3 minutes; select **Refresh** until it appears.

### B. Review Catalyst's recommendation

Catalyst proposes waves from **dependencies, readiness and risk**. Check each part:

| Section | What to check |
|---|---|
| **Waves** table | Which workload lands in which wave. Compare with the target table above. |
| **Reasoning** | Why Catalyst grouped things that way. Great to read aloud in a demo. |
| **Cross-wave dependencies** | E.g. *hotel-web → hotel-sql:1433* if they're in different waves. That's acceptable here: SQL moves first, and [07](07-sql-to-sqlmi.md) updates the connection strings. |
| **Risks** | End-of-support OS/DB, readiness warnings (WCF, Java 8) |

Optional: ask the Catalyst agent *"Explain why hotel-svc is in wave 2 and what blocks it."*

### C. Adjust the waves (Configure → CSV round trip)

Waves are edited through a CSV, not drag-and-drop.

**C1.** Select **Configure** → **Export** (CSV).

**C2.** Open the CSV in Excel. There's **one row per workload**. Only edit the **Wave name** column. Don't change status or ID columns.

| Workload | Wave name |
|---|---|
| hotel-files, hotel-pg (and PG instance) | `Wave0-FilesPG` |
| hotel-sql (and `HotelDb`) | `Wave1-SQLMI` |
| hotel-web, hotel-svc, hotel-java (and their web apps) | `Wave2-Modernize` |
| anything left / to rehost | `Wave3-Rehost` |

**C3.** Save → back in the portal, **Import** the CSV → wait for **validation** → **Save**.

**C4.** Optional: **Download** the plan to share with the customer.

### D. Commit

**D1.** Select **Review and commit waves** → confirm.

**D2.** In the left menu, open **Execute → Waves**. The four waves are listed there.

### E. Run a wave (Execute → Waves) – optional

You can drive the migrations from the wave or directly from [06](06-lift-and-shift.md) and [06b](06b-agent-based-physical.md). Both use the same replication engine.

**E1.** Open **Wave3-Rehost** → **Overview** → **Add** → **Applications** or **Workloads** to add anything missing.

**E2.** Open the **Execution plan** tab → **Generate**. Catalyst builds ordered steps with **Depends on** links and **approval** steps.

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

- A committed wave plan with four waves under **Execute → Waves**.
- Each wave can generate an execution plan: real migration steps for servers, SQL MI and file shares, and acknowledgement steps for app workloads.

## Notes

- Committed waves set the order you follow in docs 06–12. In a live demo, you can run them in any order; each scenario in the lab is independent.
- Catalyst **executes** server, SQL MI and file-share moves. Web, AKS, ACA and PostgreSQL moves are **assessed and planned** in Catalyst, then **executed** with GitHub Copilot modernization + IaC.
## Cleanup

No cost.

## Learn

- [Wave migrations overview](https://learn.microsoft.com/azure/migrate/wave-migrations-overview?view=migrate)
- [Configure a wave plan (preview)](https://learn.microsoft.com/azure/migrate/configure-customize-wave?view=migrate)
- [Dependency analysis](https://learn.microsoft.com/azure/migrate/concepts-dependency-visualization)
