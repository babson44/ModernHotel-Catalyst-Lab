# 04 – Assess & build the business case

> **Goal:** turn discovery into decisions – Azure VM, Azure SQL, web app (ASP.NET + Java) and PostgreSQL assessments, a business case that highlights **end-of-support** risk, and questions to the **Catalyst agent**.
> **Time:** 45–60 min (assessments compute in minutes; performance-based sizing needs ≥ 1 day of data for best results).
> **Product:** Azure Catalyst (formerly Azure Migrate).

| ← Prev | [02](02-discover-appliance.md) / [03b](03b-discover-import.md) | Next → | [05 – Wave planning](05-wave-planning.md) |
|---|---|---|---|

## Feature status

| Capability | Status |
|---|---|
| Azure VM, Azure SQL, Web app (App Service / AKS) assessments | GA |
| Business case | GA |
| Java web app → Azure Container Apps target | Preview |
| PostgreSQL assessment | **Preview** ([Learn tutorial](https://learn.microsoft.com/search/?terms=Assess%20PostgreSQL%20workloads%20for%20migration%20using%20Azure%20Catalyst)) |
| Catalyst agent | **Conflict** – see [below](#catalyst-agent) |

## Prerequisites

Discovery complete in [02](02-discover-appliance.md) (ideally 24 h+ of performance data).

## Steps

### A. Group the estate

Project → **Servers, databases and web apps** → **Groups** (or select servers → *Create group*):

| Group | Members |
|---|---|
| `grp-hotel-all` | all 6 guests |
| `grp-hotel-web-tier` | hotel-web, hotel-svc, hotel-java |
| `grp-hotel-data` | hotel-sql, hotel-pg, hotel-files |

### B. Azure VM assessment

1. **Assess → Azure VM**, group `grp-hotel-all`.
2. Settings: target region = lab region, sizing **Performance-based**, percentile 95th, comfort factor 1.3, savings options (RI/Savings plan) as you like, Security: **Trusted Launch** where supported (verify setting name).
3. Review readiness: all **Ready** (Gen2, no Secure Boot, supported OS). Note **support status** for Windows Server 2016 – extended support ends **12 Jan 2027** (verify current date in the report).

### C. Azure SQL assessment

1. **Assess → Azure SQL**, select `hotel-sql\MSSQLSERVER`.
2. Target = **Recommended** to compare:

| Target | Expectation for `HotelDb` |
|---|---|
| Azure SQL Managed Instance | Ready – **chosen path** ([07](07-sql-to-sqlmi.md)) |
| Azure SQL Database (incl. **Hyperscale**) | Ready / small issues – compare tier & cost |
| SQL Server on Azure VM | Ready – rehost option |

3. Flag: **SQL Server 2016** – extended support **ended 14 July 2026**. Migrating to Azure SQL removes the ESU need; SQL Server on Azure VM gets free ESUs (verify current ESU terms).

### D. Web app assessment

1. **Assess → Web apps**: hotel-web (ASP.NET MVC 5), hotel-svc (WCF), `loyalty` (Tomcat/Java 8).
2. Targets: **App Service** (hotel-web), **AKS** (hotel-svc, containers), **Azure Container Apps** (loyalty – preview target). Note blockers (e.g. WCF bindings) – these feed GitHub Copilot modernization in [08](08-dotnet-to-appservice-copilot.md)–[10](10-java-to-aca.md).

### E. PostgreSQL assessment (preview)

**Assess → PostgreSQL** (verify label) → hotel-pg PostgreSQL 14 → target **Azure Database for PostgreSQL flexible server**. See [11](11-postgres-assessment.md).

### F. Business case

1. **Business case → Build**: name `bc-grand-azure-hotel`, scope all servers + SQL + web apps, target region, migration strategy **Azure recommended** (PaaS preferred), discount (if any), currency.
2. Review: on-prem vs Azure TCO, year-on-year savings, **quick wins**, and **end-of-support** callouts for WS2016 and SQL 2016 (ESU cost avoided).
3. Export the business case (Excel) for the customer conversation.

📸 *Screenshot placeholder: business case overview – TCO comparison and "servers/SQL out of support" tile.*

## Catalyst agent

> ⚠️ **Status conflict:** public Learn docs describe the **Azure Catalyst agent** (built on Azure Copilot) as **preview**; internal Ignite 2026 briefings describe it as **GA**. Present it as *"preview in public docs at time of writing"* unless the portal shows otherwise.

Prerequisites (Learn): permissions on the Catalyst project and **Azure Copilot enabled for the tenant** ([manage access](https://learn.microsoft.com/azure/copilot/manage-access)). Open Azure Copilot in the portal (or the agent pane in the Catalyst project – verify) and try:

| Prompt | Expect |
|---|---|
| *Summarize the servers discovered in project migr-mhcat and their OS support status.* | 6 servers, WS2016 near EOS, Ubuntu 22.04 |
| *Which SQL Server instances are out of support and what are my target options?* | hotel-sql, SQL 2016, MI / SQL DB / SQL VM |
| *What are the dependencies of hotel-web?* | hotel-sql:1433, hotel-svc:80 |
| *Propose migration waves for the Grand Azure Hotel with dependencies kept together.* | Wave suggestions → [05](05-wave-planning.md) |
| *Estimate monthly Azure cost if I move hotel-web to App Service and hotel-sql to SQL MI.* | Cost range from assessments |
| *Create an Azure VM assessment for grp-hotel-all with performance-based sizing.* | Agent-guided assessment creation (if supported) |

## Expected result

Four assessment types + a business case that tells the story: **cost savings + end-of-support risk removal** for the Grand Azure Hotel.

## Cleanup

Assessments and business cases have no cost.

## Learn

- [Create an Azure VM assessment](https://learn.microsoft.com/azure/migrate/how-to-create-assessment)
- [Azure SQL assessment overview](https://learn.microsoft.com/azure/migrate/concepts-azure-sql-assessment-calculation)
- [Web app assessment](https://learn.microsoft.com/azure/migrate/concepts-azure-webapps-assessment-calculation)
- [Build a business case](https://learn.microsoft.com/azure/migrate/how-to-build-a-business-case)
- *Azure Catalyst agent* – [search Learn](https://learn.microsoft.com/search/?terms=Azure%20Catalyst%20agent)
- [SQL Server 2016 lifecycle](https://learn.microsoft.com/lifecycle/products/sql-server-2016) · [Windows Server 2016 lifecycle](https://learn.microsoft.com/lifecycle/products/windows-server-2016)
