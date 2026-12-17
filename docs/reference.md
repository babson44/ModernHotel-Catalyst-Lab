# Reference

<!-- journey:header -->
<sub>🗺️ [Journey](START-HERE.md) › [1 Prepare](00-prereqs.md) › [2 Deploy](01-deploy.md) › [3 Discover](02-discover-appliance.md) › [4 Assess](04-assess-business-case.md) › [5 Plan waves](05-wave-planning.md) › [6 Migrate](05b-execute-waves.md) › [7 Code and AI](13-code-insights-modernize-cli.md)</sub>
<!-- /journey:header -->

Everything you may want to look up but don't need to follow step by step: what gets deployed, the full scenario list,
cost, every guide, the repository layout and security notes. To *do* the lab, go to [Start here](START-HERE.md).

## What gets deployed vs. what you deploy later

| Deployed by the template (always on) | Deployed at migration time (`targets/`, optional) |
|---|---|
| Hyper-V host VM + data disk, Bastion, NAT Gateway, simulated on-prem VNet | Azure SQL Managed Instance (`targets/sqlmi.bicep`) |
| Key Vault, Log Analytics, Azure Migrate/Catalyst project, Recovery Services vault | App Service plan + web app (`targets/appservice.bicep`) |
| Empty landing-zone VNet with spoke subnets, peered to the on-prem VNet | AKS, Container Apps environment, ACR (`aks`, `aca`, `acr`) |
| Optional `hotel-legacy-phys` VM (agent-based "physical" server) | PostgreSQL Flexible, Azure Files storage, replication appliance VM (`postgres-flex`, `storage-files`, `replication-appliance`) |

Expensive targets are **never** pre-created. See [targets/README.md](../targets/README.md).

## Scenarios

| # | Workload in the lab | Catalyst / Copilot scenario | Guide |
|---|---|---|---|
| 1 | All Hyper-V guests | Agentless Hyper-V discovery with the appliance, dependency analysis | [02](02-discover-appliance.md) |
| 2 | All guests (as physical) | Offline **Catalyst Collector** discovery → export → import | [03](03-discover-collector.md) |
| 3 | ~30-server VMware estate (sample files) | **Import** discovery from RVTools / CMDB CSV | [03b](03b-discover-import.md) |
| 4 | Whole estate | Assessment, **end-of-support** flags (WS2016, SQL 2016), business case | [04](04-assess-business-case.md) |
| 5 | Whole estate | **Wave planning** (app-centric waves) and **wave execution**: Storage Mover, DMS, replication, approvals, custom scripts | [05](05-wave-planning.md) · [05b](05b-execute-waves.md) |
| 6 | All Hyper-V guests | **Lift-and-shift** to Azure VMs (agentless), incl. **Trusted Launch / Confidential VM** targets | [06](06-lift-and-shift.md) |
| 7 | `hotel-legacy-phys` | **Agent-based** migration of a physical server (replication appliance + Mobility service) | [06b](06b-agent-based-physical.md) |
| 8 | `hotel-sql` (SQL Server 2016) | SQL assessment (SQL MI, SQL DB / Hyperscale, SQL on VM) → **Azure SQL MI** migration | [07](07-sql-to-sqlmi.md) |
| 9 | `hotel-web` (ASP.NET MVC 5, .NET 4.8) | Web-app assessment → **App Service** (or App Service Managed Instance); Copilot upgrade to modern .NET | [08](08-dotnet-to-appservice-copilot.md) |
| 10 | `hotel-svc` (WCF, .NET 4.8) | Copilot upgrade + containerize → **AKS** | [09](09-wcf-to-aks.md) |
| 11 | `hotel-java` (Java 8, Spring Boot 2.7, Tomcat 9) | Java assessment; Copilot upgrade to Java 21 / Spring Boot 3 / Jakarta → **Azure Container Apps** | [10](10-java-to-aca.md) |
| 12 | `hotel-pg` (PostgreSQL 14) | PostgreSQL assessment → **Azure Database for PostgreSQL Flexible** | [11](11-postgres-assessment.md) |
| 13 | `hotel-files` (SMB share) | File share → **Azure Files** with Storage Mover | [12](12-files-to-azure-files.md) |
| 14 | Legacy source code | Code insights, `modernize` CLI, governance **rulebook** + custom skills | [13](13-code-insights-modernize-cli.md) |
| 15 | `app/modern` (.NET 10) | **Microsoft Foundry agent** over the modernized hotel API | [14](14-ai-agent-foundry.md) |

> **GA vs. preview.** Several capabilities used here are in preview (for example the PostgreSQL assessment and App Service Managed Instance), and public documentation and internal briefings disagree on whether the Catalyst agent experience is GA or preview. Each guide marks its features; always check the linked Microsoft Learn page before relying on one in production.

## Architecture (text version)

The same architecture as the [diagrams in the README](../README.md#architecture), as a Mermaid flowchart.

<details><summary>Show the Mermaid diagram</summary>

```mermaid
flowchart LR
  subgraph AZ["Azure subscription (resource group)"]
    direction LR
    subgraph ONPREM["vnet-onprem  (simulated datacenter)"]
      direction TB
      BAS["Azure Bastion"]
      NAT["NAT Gateway<br/>(outbound only)"]
      subgraph HOST["Hyper-V host VM  - Windows Server 2022, Standard_E16s_v5<br/>no public IP, auto-shutdown 19:00 UTC"]
        direction TB
        SW["Internal switch + NAT 'LabNAT'<br/>192.168.10.0/24"]
        WEB["hotel-web .11<br/>WS2016 + IIS<br/>ASP.NET MVC 5 / .NET 4.8"]
        SVC["hotel-svc .12<br/>WS2016 + IIS<br/>WCF / .NET 4.8"]
        SQL["hotel-sql .13<br/>WS2016 + SQL Server 2016"]
        JAVA["hotel-java .14<br/>Ubuntu 22.04<br/>Tomcat 9 + Java 8 + Spring Boot 2.7"]
        PG["hotel-pg .15<br/>Ubuntu 22.04 + PostgreSQL 14"]
        FILES["hotel-files .16<br/>WS2016 SMB share"]
        APP["azmigrate-appliance .20<br/>Hyper-V appliance (pre-staged)"]
        SW --- WEB & SVC & SQL & JAVA & PG & FILES & APP
      end
      PHYS["hotel-legacy-phys (optional)<br/>WS2016 Azure VM treated as a PHYSICAL server<br/>agent-based migration"]
    end
    subgraph PLAT["Platform"]
      KV["Key Vault<br/>(lab secrets)"]
      LAW["Log Analytics"]
      MIG["Azure Migrate / Catalyst project"]
      RSV["Recovery Services vault"]
    end
    subgraph LZ["vnet-lz  (empty landing-zone spoke, peered)"]
      S1["snet-migrated-vms"]
      S2["snet-appsvc-integration"]
      S3["snet-aca"]
      S4["snet-aks"]
      S5["snet-sqlmi (delegated)"]
    end
    TGT["targets/*.bicep - deployed on demand:<br/>SQL MI, App Service, AKS, ACA,<br/>PostgreSQL Flexible, Azure Files"]
  end
  BAS --> HOST
  HOST --> NAT
  APP -. discovery + replication .-> MIG
  PHYS -. agent-based .-> MIG
  MIG -. migrate / modernize .-> LZ
  TGT -.-> LZ
```

</details>

## Cost (estimate)

These are rough **pay-as-you-go list-price estimates** for a US region at the time of writing. Check the [Azure pricing calculator](https://azure.microsoft.com/pricing/calculator/) for your region and agreement.

| Resource | Approx. per hour | Approx. per month 24x7 |
|---|---|---|
| Host `Standard_E16s_v5` (compute only) | ~$1.01 | ~$735 |
| …plus Windows Server license if you do **not** use Azure Hybrid Benefit | ~+$0.74 | ~+$540 |
| 1 TB Premium SSD data disk + OS disk | – | ~$140 |
| Azure Bastion (Standard) | ~$0.29 | ~$210 |
| NAT Gateway + public IP | ~$0.05 | ~$35 + data |
| `hotel-legacy-phys` `Standard_B2ms` (optional) | ~$0.08 (+license) | ~$60+ |
| Key Vault, Log Analytics, Migrate project, RSV | usage-based | low |

* **Auto-shutdown** (on by default at 19:00 UTC) stops the VMs; compute is then not billed, but disks, Bastion and NAT Gateway are. Set `deployBastion=false` and use another access path if you want to drop Bastion's cost.
* Targets deployed later (SQL MI, AKS, etc.) are billed separately. **SQL MI is the most expensive item; delete it as soon as you finish [doc 07](07-sql-to-sqlmi.md).**
* Delete everything with `azd down --purge` or by deleting the resource group.

<a id="all-guides"></a>

## All guides

| Doc | Topic |
|---|---|
| [00-prereqs](00-prereqs.md) | Roles, resource providers, Catalyst/Copilot tenant settings, region |
| [00b-regions-and-sizes](00b-regions-and-sizes.md) | Region finder, all supported host sizes (Full, AMD, v6, Lite 64 GB), quota |
| [01-deploy](01-deploy.md) | Deploy, monitor bootstrap, parameters |
| [01b-what-happens-step-by-step](01b-what-happens-step-by-step.md) | Plain-English walkthrough: every resource, every bootstrap step, how to check progress |
| [01c-apps-and-access](01c-apps-and-access.md) | Every app, server, URL and sign-in, plus one-line health checks |
| [02-discover-appliance](02-discover-appliance.md) | Register the Hyper-V appliance, agentless discovery, dependencies |
| [03-discover-collector](03-discover-collector.md) | Offline Catalyst Collector |
| [03b-discover-import](03b-discover-import.md) | Import RVTools / CMDB data ([samples/import](../samples/import)) |
| [04-assess-business-case](04-assess-business-case.md) | Assessments, end-of-support, business case |
| [05-wave-planning](05-wave-planning.md) | Wave planning |
| [05b-execute-waves](05b-execute-waves.md) | Run the waves: targets per wave (`Deploy-WaveTargets.ps1`), Configure parameters, approvals, sign-off |
| [06-lift-and-shift](06-lift-and-shift.md) | Agentless Hyper-V → Azure VM, Trusted Launch / CVM |
| [06b-agent-based-physical](06b-agent-based-physical.md) | Agent-based migration of `hotel-legacy-phys` |
| [07-sql-to-sqlmi](07-sql-to-sqlmi.md) | SQL Server 2016 → Azure SQL MI (+ SQL DB / Hyperscale / SQL VM assessment) |
| [08-dotnet-to-appservice-copilot](08-dotnet-to-appservice-copilot.md) | ASP.NET MVC 5 → App Service with Copilot modernization |
| [09-wcf-to-aks](09-wcf-to-aks.md) | WCF → modern .NET container on AKS |
| [10-java-to-aca](10-java-to-aca.md) | Spring Boot 2.7 / Java 8 → Java 21 / Spring Boot 3 on Container Apps |
| [11-postgres-assessment](11-postgres-assessment.md) | PostgreSQL → Azure Database for PostgreSQL Flexible |
| [12-files-to-azure-files](12-files-to-azure-files.md) | SMB share → Azure Files with Storage Mover |
| [13-code-insights-modernize-cli](13-code-insights-modernize-cli.md) | `modernize` CLI, rulebook ([.github/modernize](../.github/modernize)), custom skills |
| [14-ai-agent-foundry](14-ai-agent-foundry.md) | Foundry agent over the modernized hotel API |
| [99-troubleshooting](99-troubleshooting.md) | Known issues and fixes |
| [START-HERE](START-HERE.md) | The journey: paths, stages, what to do while you wait, and the checklist of every manual step |
| [reference](reference.md) | This page |

## Repository layout

```text
infra/            main.bicep (+ compiled azuredeploy.json), modules/
targets/          optional migration targets (SQL MI, App Service, AKS, ACA, PostgreSQL, Files)
scripts/          host bootstrap (host/), guest installers (guests/), physical server, lab utilities
app/legacy-dotnet ASP.NET MVC 5 web + WCF service on .NET Framework 4.8, SQL Server schema/seed
app/legacy-java   Spring Boot 2.7 WAR on Java 8 / Tomcat 9, PostgreSQL schema/seed
app/modern        .NET 10 "after" reference app (API + Web) used by the AI agent
samples/import    RVTools / CMDB sample files for import-based discovery
.github/          build + release workflows, modernize rulebook, custom Copilot skills
docs/             step-by-step guides
```

App packages are **built in GitHub Actions** and attached to a GitHub Release (`release.yml`, tag `v*`). The host downloads them from `releases/download/<appReleaseTag>/`; nothing is compiled inside the guests.

<a id="security-notes"></a>

## Security notes

* No public IP on the lab VMs; access is through Azure Bastion only, outbound through NAT Gateway.
* Secrets are generated or passed at deployment time, stored in **Key Vault** (`lab-admin-password`, `hotel-sql-app-password`, `loyalty-pg-app-password`), and sent to the VM only through `protectedSettings`. Temporary files containing them are deleted after use.
* Applications use dedicated database logins (`hotel_app`, `loyalty_app`), not `sa` / `postgres`.
* This is a **lab**. The guests intentionally run end-of-support software (Windows Server 2016, SQL Server 2016, Java 8) to make the migration story realistic. Don't expose them to the internet or reuse them in production.

<!-- journey:footer -->

---

| Previous | | Next |
|:---|:---:|---:|
| ⬅️ [Start here](START-HERE.md) | 🗺️ [Journey](START-HERE.md) | [99 – Troubleshooting](99-troubleshooting.md) ➡️ |
<!-- /journey:footer -->
