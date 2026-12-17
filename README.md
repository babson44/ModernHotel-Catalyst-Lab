# ModernHotel Catalyst Lab

[![Deploy to Azure](https://aka.ms/deploytoazurebutton)](https://portal.azure.com/#create/Microsoft.Template/uri/https%3A%2F%2Fraw.githubusercontent.com%2Fbabson44%2FModernHotel-Catalyst-Lab%2Fmain%2Finfra%2Fazuredeploy.json/createUIDefinitionUri/https%3A%2F%2Fraw.githubusercontent.com%2Fbabson44%2FModernHotel-Catalyst-Lab%2Fmain%2Finfra%2FcreateUiDefinition.json)
[![Visualize](https://raw.githubusercontent.com/Azure/azure-quickstart-templates/master/1-CONTENTS/images/visualizebutton.svg?sanitize=true)](http://armviz.io/#/?load=https%3A%2F%2Fraw.githubusercontent.com%2Fbabson44%2FModernHotel-Catalyst-Lab%2Fmain%2Finfra%2Fazuredeploy.json)
[![Bicep build](https://github.com/babson44/ModernHotel-Catalyst-Lab/actions/workflows/bicep-build.yml/badge.svg)](https://github.com/babson44/ModernHotel-Catalyst-Lab/actions/workflows/bicep-build.yml)
[![Release](https://github.com/babson44/ModernHotel-Catalyst-Lab/actions/workflows/release.yml/badge.svg)](https://github.com/babson44/ModernHotel-Catalyst-Lab/actions/workflows/release.yml)
[![Traffic dashboard](https://img.shields.io/badge/traffic-dashboard-blue)](metrics/DASHBOARD.md)

A **one-click, simulated on-premises hotel estate** in Azure, built to be **discovered, assessed, planned, migrated and modernized with Azure Catalyst** (the evolution of Azure Migrate announced at Ignite, Nov 2026) and **GitHub Copilot modernization**. The lab ends with a **Microsoft Foundry AI agent** running on top of the modernized hotel API.

A Windows Server 2022 Azure VM runs **nested Hyper-V**. Inside it, a data-driven bootstrap builds six legacy "on-prem" guests (Windows Server 2016 + SQL Server 2016, Ubuntu 22.04), installs prebuilt legacy apps from this repo's GitHub Releases, and pre-stages the **Azure Migrate/Catalyst Hyper-V appliance**. An optional small Azure VM plays the role of a **physical server** for the agent-based migration path.

> **Status: v0.1 – not yet validated end-to-end.** The templates, scripts and apps are complete, but the first full deployment test is still pending. See [MANIFEST.md](MANIFEST.md) for exactly what has and has not been validated, and [docs/99-troubleshooting.md](docs/99-troubleshooting.md) if something goes wrong.

---

## Architecture

**1. What the Deploy to Azure button creates** (and where each app lands after migration):

![Azure architecture: resource group, on-premises VNet with Bastion, Hyper-V host and physical server, landing-zone VNet with migration targets, shared services](docs/images/architecture-azure.png)

**2. Inside the Hyper-V host**, your simulated on-premises datacenter: six hotel servers on the LabNAT network plus the Catalyst appliance:

![Inside the nested Hyper-V host: host services, LabNAT switch, web/app/data tiers, Catalyst appliance and the Azure target for each server](docs/images/architecture-onprem.png)

**3. How it moves to Azure**: four app-centric migration waves, what each one moves, who moves it (Catalyst or you with GitHub Copilot) and the command that creates its targets ([05](docs/05-wave-planning.md), [05b](docs/05b-execute-waves.md)):

![Migration waves: Wave 0 files to Azure Files, Wave 1 loyalty app and PostgreSQL to Container Apps and Flexible Server, Wave 2 web, WCF and SQL to App Service, AKS and SQL MI, Wave 3 rehost to Azure VM](docs/images/wave-plan.png)

<details><summary>Text version (Mermaid)</summary>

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

### What gets deployed vs. what you deploy later

| Deployed by the template (always on) | Deployed at migration time (`targets/`, optional) |
|---|---|
| Hyper-V host VM + data disk, Bastion, NAT Gateway, simulated on-prem VNet | Azure SQL Managed Instance (`targets/sqlmi.bicep`) |
| Key Vault, Log Analytics, Azure Migrate/Catalyst project, Recovery Services vault | App Service plan + web app (`targets/appservice.bicep`) |
| Empty landing-zone VNet with spoke subnets, peered to the on-prem VNet | AKS, Container Apps environment, ACR (`aks`, `aca`, `acr`) |
| Optional `hotel-legacy-phys` VM (agent-based "physical" server) | PostgreSQL Flexible, Azure Files storage, replication appliance VM (`postgres-flex`, `storage-files`, `replication-appliance`) |

Expensive targets are **never** pre-created. See [targets/README.md](targets/README.md).

---

## Scenarios

| # | Workload in the lab | Catalyst / Copilot scenario | Guide |
|---|---|---|---|
| 1 | All Hyper-V guests | Agentless Hyper-V discovery with the appliance, dependency analysis | [02](docs/02-discover-appliance.md) |
| 2 | All guests (as physical) | Offline **Catalyst Collector** discovery → export → import | [03](docs/03-discover-collector.md) |
| 3 | ~30-server VMware estate (sample files) | **Import** discovery from RVTools / CMDB CSV | [03b](docs/03b-discover-import.md) |
| 4 | Whole estate | Assessment, **end-of-support** flags (WS2016, SQL 2016), business case | [04](docs/04-assess-business-case.md) |
| 5 | Whole estate | **Wave planning** (app-centric waves) and **wave execution**: Storage Mover, DMS, replication, approvals, custom scripts | [05](docs/05-wave-planning.md) · [05b](docs/05b-execute-waves.md) |
| 6 | All Hyper-V guests | **Lift-and-shift** to Azure VMs (agentless), incl. **Trusted Launch / Confidential VM** targets | [06](docs/06-lift-and-shift.md) |
| 7 | `hotel-legacy-phys` | **Agent-based** migration of a physical server (replication appliance + Mobility service) | [06b](docs/06b-agent-based-physical.md) |
| 8 | `hotel-sql` (SQL Server 2016) | SQL assessment (SQL MI, SQL DB / Hyperscale, SQL on VM) → **Azure SQL MI** migration | [07](docs/07-sql-to-sqlmi.md) |
| 9 | `hotel-web` (ASP.NET MVC 5, .NET 4.8) | Web-app assessment → **App Service** (or App Service Managed Instance); Copilot upgrade to modern .NET | [08](docs/08-dotnet-to-appservice-copilot.md) |
| 10 | `hotel-svc` (WCF, .NET 4.8) | Copilot upgrade + containerize → **AKS** | [09](docs/09-wcf-to-aks.md) |
| 11 | `hotel-java` (Java 8, Spring Boot 2.7, Tomcat 9) | Java assessment; Copilot upgrade to Java 21 / Spring Boot 3 / Jakarta → **Azure Container Apps** | [10](docs/10-java-to-aca.md) |
| 12 | `hotel-pg` (PostgreSQL 14) | PostgreSQL assessment → **Azure Database for PostgreSQL Flexible** | [11](docs/11-postgres-assessment.md) |
| 13 | `hotel-files` (SMB share) | File share → **Azure Files** with Storage Mover | [12](docs/12-files-to-azure-files.md) |
| 14 | Legacy source code | Code insights, `modernize` CLI, governance **rulebook** + custom skills | [13](docs/13-code-insights-modernize-cli.md) |
| 15 | `app/modern` (.NET 10) | **Microsoft Foundry agent** over the modernized hotel API | [14](docs/14-ai-agent-foundry.md) |

> **GA vs. preview.** Several capabilities used here are in preview (for example the PostgreSQL assessment and App Service Managed Instance), and public documentation and internal briefings disagree on whether the Catalyst agent experience is GA or preview. Each guide marks its features; always check the linked Microsoft Learn page before relying on one in production.

---

## Quick start

### 0. Run the preflight (about 5 minutes, do not skip)

Most failed deployments are caused by the subscription, not the lab: an unregistered resource provider or feature flag (very common on Microsoft internal / MCAPS subscriptions: `SubscriptionNotRegisteredForFeature` on the Bastion or NAT public IP), no capacity for the VM size, or no quota. The preflight finds all of that **before** you deploy and fixes what can be fixed.

It runs in **two steps**, one command each: first *find* a region, then *prepare* it. Open **[Azure Cloud Shell](https://shell.azure.com)** in the subscription you will use. **PowerShell or Bash both work** (the commands start with `pwsh`).

#### Step 0.1 – Find a region that works (read-only, changes nothing)

```bash
git clone --depth 1 https://github.com/babson44/ModernHotel-Catalyst-Lab; cd ModernHotel-Catalyst-Lab
pwsh ./scripts/Test-LabPrerequisites.ps1 -FindRegion
```

It scans 18 regions (about 15 seconds each) and shows a table:

| Verdict | Meaning |
|---|---|
| **BEST** | Everything works: the lab and every migration wave target. Pick one of these. |
| **OK** | The lab deploys and you can discover, assess and plan waves, but some wave targets are unavailable there (listed in *WaveTargets*). |
| **NO** | No capacity or quota for the host VM. Don't use it. |

At the bottom it prints a **`Next:`** line with *your* recommended region already filled in. *Catalyst: Central US* just means the Catalyst project (metadata only) is created in Central US; your VMs stay in the region you pick. If `git clone` says the folder already exists, that's fine: the `cd` still runs.

#### Step 0.2 – Prepare the region you picked (registers what's missing, free)

Copy this line, **replace `YOUR_REGION`** with a region marked **BEST** (or OK) in *your* Step 0.1 table, written exactly as in its *Region* column (for example `swedencentral`), then run it:

```bash
pwsh ./scripts/Test-LabPrerequisites.ps1 -Fix -Location YOUR_REGION
```

> Every subscription gets different results, so there is no "right" region to copy from this page. Shortcut: the `Next:` line printed by Step 0.1 is this same command with your best region already filled in. If you added `-Lite` in Step 0.1, add it here too.

It checks your permissions, **picks VM sizes that work in that region** (if the default is blocked or out of quota), checks vCPU quota, then **registers any missing resource providers and feature flags** (`-Fix`; free, nothing is created). It ends with one of:

- **READY**: it prints the **region, host VM size and physical server size** to use. Write them down for Step 2.
- **NOT READY**: fix the FAIL lines. Feature flags (like the BYOIP one on MCAPS subscriptions) can stay *Pending* for 10-15 minutes: wait and **run the same line again** until they show *Registered*.

Only 64 GB of quota or capacity available? Add `-Lite` to both steps (uses the E8/D16 Lite profile). All options: [docs/00b-regions-and-sizes.md](docs/00b-regions-and-sizes.md).

> **Then deploy with the same values.** In the *Deploy to Azure* form (Step 2), pick the **region**, **host VM size** and **physical server size** that the READY line printed.

### 1. Prerequisites

* Azure subscription where you are **Owner** (or Contributor + User Access Administrator) on the target resource group, plus the Azure Migrate roles in [docs/00-prereqs.md](docs/00-prereqs.md).
* **Quota:** 16 vCPUs for the host in the family of the size you pick (*Standard ESv5 Family* for the default `Standard_E16s_v5`; AMD, v6 and Lite alternatives in [00b](docs/00b-regions-and-sizes.md)) and 2 vCPUs of *Standard BS Family* for `hotel-legacy-phys` (or untick it). The preflight checks this.
* Region: any region where the preflight prints **READY**. The Catalyst project is automatically placed in Central US if the lab region can't host it (override with `catalystProjectLocation`).
* Resource providers and the `AllowBringYourOwnPublicIpAddress` feature: registered by the preflight `-Fix` (or run `./scripts/Register-ResourceProviders.ps1`, Bash: `./scripts/register-resource-providers.sh`).

### 2. Deploy

**Option A – Deploy to Azure button:** click the button at the top. The portal form has three tabs: **Basics** (subscription, a **new resource group in the region that passed the preflight**, name prefix, admin user and password), **VM sizes** (only sizes the lab supports are listed, and the portal greys out the ones your subscription can't use in that region) and **Options** (Bastion, physical server, auto-shutdown, ...). Release pins (`appReleaseTag`, `_artifactsLocation`) are not in the form; they keep their defaults.

> ⚠️ **Write down the admin password.** It is stored in the lab Key Vault, but on Microsoft internal / MCAPS subscriptions a policy turns off the vault's public access, so the portal shows *"Public network access is disabled"* (or *"The operation is not allowed by RBAC"*) when you open the secrets. You can always get it back from Cloud Shell with `./scripts/Get-LabPassword.ps1 -ResourceGroup <rg>` (it asks the host, which reaches the vault through its private endpoint). Don't use **Reset password** on the host: the nested servers keep the original password.

**Option B – Azure Developer CLI:**

```bash
azd auth login
azd env new hotel-lab
azd env set AZURE_LOCATION centralus
azd up            # prompts for adminPassword (stored in the azd env, then in Key Vault)
```

Template deployment takes ~15 minutes. **Guest bootstrap then runs on the host for ~2–3 hours**: it downloads evaluation media and Ubuntu cloud images, builds the guest disks, creates the VMs (Secure Boot off, for migration compatibility), installs the apps from the [latest release](https://github.com/babson44/ModernHotel-Catalyst-Lab/releases), smoke-tests them and pre-stages the appliance.

### 3. Check progress

Connect to the host through **Bastion** and open `C:\Lab\LAB-STATUS.md` (desktop shortcut), or run:

```powershell
C:\Lab\scripts\Get-LabStatus.ps1
```

Logs are in `C:\Lab\logs`. Full walkthrough: [docs/01-deploy.md](docs/01-deploy.md). Step-by-step explanation: [docs/01b-what-happens-step-by-step.md](docs/01b-what-happens-step-by-step.md).

### 4. Do the manual steps

Some steps need a human (portal keys, device-code sign-in, tenant settings). They are all listed in **[docs/MANUAL-STEPS.md](docs/MANUAL-STEPS.md)**.

---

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
* Targets deployed later (SQL MI, AKS, etc.) are billed separately. **SQL MI is the most expensive item; delete it as soon as you finish [doc 07](docs/07-sql-to-sqlmi.md).**
* Delete everything with `azd down --purge` or by deleting the resource group.

---

## Documentation

| Doc | Topic |
|---|---|
| [00-prereqs](docs/00-prereqs.md) | Roles, resource providers, Catalyst/Copilot tenant settings, region |
| [00b-regions-and-sizes](docs/00b-regions-and-sizes.md) | Region finder, all supported host sizes (Full, AMD, v6, Lite 64 GB), quota |
| [01-deploy](docs/01-deploy.md) | Deploy, monitor bootstrap, parameters |
| [01b-what-happens-step-by-step](docs/01b-what-happens-step-by-step.md) | Plain-English walkthrough: every resource, every bootstrap step, how to check progress |
| [01c-apps-and-access](docs/01c-apps-and-access.md) | Every app, server, URL and sign-in, plus one-line health checks |
| [02-discover-appliance](docs/02-discover-appliance.md) | Register the Hyper-V appliance, agentless discovery, dependencies |
| [03-discover-collector](docs/03-discover-collector.md) | Offline Catalyst Collector |
| [03b-discover-import](docs/03b-discover-import.md) | Import RVTools / CMDB data ([samples/import](samples/import)) |
| [04-assess-business-case](docs/04-assess-business-case.md) | Assessments, end-of-support, business case |
| [05-wave-planning](docs/05-wave-planning.md) | Wave planning |
| [05b-execute-waves](docs/05b-execute-waves.md) | Run the waves: targets per wave (`Deploy-WaveTargets.ps1`), Configure parameters, approvals, sign-off |
| [06-lift-and-shift](docs/06-lift-and-shift.md) | Agentless Hyper-V → Azure VM, Trusted Launch / CVM |
| [06b-agent-based-physical](docs/06b-agent-based-physical.md) | Agent-based migration of `hotel-legacy-phys` |
| [07-sql-to-sqlmi](docs/07-sql-to-sqlmi.md) | SQL Server 2016 → Azure SQL MI (+ SQL DB / Hyperscale / SQL VM assessment) |
| [08-dotnet-to-appservice-copilot](docs/08-dotnet-to-appservice-copilot.md) | ASP.NET MVC 5 → App Service with Copilot modernization |
| [09-wcf-to-aks](docs/09-wcf-to-aks.md) | WCF → modern .NET container on AKS |
| [10-java-to-aca](docs/10-java-to-aca.md) | Spring Boot 2.7 / Java 8 → Java 21 / Spring Boot 3 on Container Apps |
| [11-postgres-assessment](docs/11-postgres-assessment.md) | PostgreSQL → Azure Database for PostgreSQL Flexible |
| [12-files-to-azure-files](docs/12-files-to-azure-files.md) | SMB share → Azure Files with Storage Mover |
| [13-code-insights-modernize-cli](docs/13-code-insights-modernize-cli.md) | `modernize` CLI, rulebook ([.github/modernize](.github/modernize)), custom skills |
| [14-ai-agent-foundry](docs/14-ai-agent-foundry.md) | Foundry agent over the modernized hotel API |
| [99-troubleshooting](docs/99-troubleshooting.md) | Known issues and fixes |
| [MANUAL-STEPS](docs/MANUAL-STEPS.md) | Checklist of every manual step |

---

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

## Security notes

* No public IP on the lab VMs; access is through Azure Bastion only, outbound through NAT Gateway.
* Secrets are generated or passed at deployment time, stored in **Key Vault** (`lab-admin-password`, `hotel-sql-app-password`, `loyalty-pg-app-password`), and sent to the VM only through `protectedSettings`. Temporary files containing them are deleted after use.
* Applications use dedicated database logins (`hotel_app`, `loyalty_app`), not `sa` / `postgres`.
* This is a **lab**. The guests intentionally run end-of-support software (Windows Server 2016, SQL Server 2016, Java 8) to make the migration story realistic. Don't expose them to the internet or reuse them in production.

---

## Impact

Repository traffic (views and clones) is collected daily by the `traffic-snapshot` workflow.

[![Traffic dashboard](https://img.shields.io/badge/traffic-dashboard-blue)](metrics/DASHBOARD.md) → see **[metrics/DASHBOARD.md](metrics/DASHBOARD.md)** for the history.

## Contributing

Issues and pull requests are welcome. Before opening a PR that touches `infra/`, run `az bicep build --file infra/main.bicep --outfile infra/azuredeploy.json` and commit the result; the **Bicep build** workflow fails if they're out of sync.
