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
| Executing migrations from a wave (servers) | Verify in portal |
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

1. Project → **Plan** → **Wave plan** (verify navigation) → **Create**.
2. Scope: the business case / assessments from [04](04-assess-business-case.md).
3. Review Catalyst's **recommended waves** – they are based on dependencies, readiness and risk. Compare with the table above.
4. Adjust: move workloads between waves (e.g. keep hotel-web + hotel-svc together if Catalyst splits them), rename waves `Wave 0 – Files & PG`, `Wave 1 – SQL MI`, `Wave 2 – App modernization`, `Wave 3 – Rehost`.
5. Resolve or acknowledge **risks** (e.g. *cross-wave dependency hotel-web → hotel-sql*: acceptable because SQL moves first and connection strings are updated in [07](07-sql-to-sqlmi.md)).
6. **Review and commit waves** → confirm.
7. Optional: ask the Catalyst agent *"Explain why hotel-svc is in wave 2 and what blocks it."*

📸 *Screenshot placeholder: wave plan board with 4 waves and dependency warnings.*

## Expected result

A committed wave plan; each wave links to its execution (server migration, database migration, or "modernize with GitHub Copilot" for app workloads).

## Notes

- Committed waves drive the order you follow in docs 06–12. In a live demo you can run them in any order – the lab is designed so each scenario is independent.
- Catalyst **executes** server, SQL MI and file-share moves; web/AKS/ACA/PostgreSQL moves are **assessed and planned** in Catalyst and executed with GitHub Copilot modernization + IaC.

## Cleanup

No cost.

## Learn

- *Configure a wave plan in Azure Catalyst (preview)* – [search Learn](https://learn.microsoft.com/search/?terms=Configure%20a%20wave%20plan%20in%20Azure%20Catalyst)
- [Dependency analysis](https://learn.microsoft.com/azure/migrate/concepts-dependency-visualization)
