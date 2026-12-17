# 00 – Prerequisites

<!-- journey:header -->
<sub>🗺️ [Journey](START-HERE.md) › **1 Prepare** › [2 Deploy](01-deploy.md) › [3 Discover](02-discover-appliance.md) › [4 Assess](04-assess-business-case.md) › [5 Plan waves](05-wave-planning.md) › [6 Migrate](05b-execute-waves.md) › [7 Code and AI](13-code-insights-modernize-cli.md)</sub>

| Stage | Needed for | Who | ⏳ Meanwhile you can |
|---|---|---|---|
| **1 Prepare** | 🟢 Required · paths A, B | 👤 You | Request quota early: increases can take hours |
<!-- /journey:header -->

> **Goal:** get your subscription, identity, quotas and workstation ready before you click **Deploy to Azure**.
> **Time:** 20–40 min (quota increases can take longer).
> **Product:** **Azure Catalyst** (formerly Azure Migrate). Resource providers and built-in role names still use `Microsoft.Migrate` / "Azure Migrate".

> **Fastest path:** run the preflight in [Azure Cloud Shell](https://shell.azure.com) (PowerShell or Bash). It checks sections 1–4 below and fixes providers and feature flags. It takes two commands; details in [README Step 0](../README.md#0-run-the-preflight-about-5-minutes-do-not-skip).
>
> **Step 0.1 – find a region** (read-only):
> ```bash
> git clone --depth 1 https://github.com/babson44/ModernHotel-Catalyst-Lab; cd ModernHotel-Catalyst-Lab
> pwsh ./scripts/Test-LabPrerequisites.ps1 -FindRegion
> ```
> **Step 0.2 – prepare it:** replace `YOUR_REGION` with a region marked BEST (or OK) in *your* Step 0.1 table (for example `swedencentral`), then run:
> ```bash
> pwsh ./scripts/Test-LabPrerequisites.ps1 -Fix -Location YOUR_REGION
> ```
> Results differ per subscription, so don't copy a region from someone else. Deploy when it prints **READY**, using the region and VM sizes it shows.

## Feature status used in this lab

| Capability | Status | Notes |
|---|---|---|
| Discovery, assessment, server migration (Hyper-V, physical) | GA | Core Catalyst |
| GitHub Copilot modernization (.NET / Java, VS Code) | GA | |
| Azure Catalyst agent (Azure Copilot) | **Conflict:** Preview in public docs, GA in internal Ignite briefings | See [04](04-assess-business-case.md#catalyst-agent) |
| Wave planning, code insights, import discovery, PostgreSQL assessment | Preview | Verify in portal |
| App Service Managed Instance | GA in select regions (Learn) – plan said preview | [08](08-dotnet-to-appservice-copilot.md) |

## 1. Azure subscription & tenant

| Requirement | Why |
|---|---|
| **Owner** on the subscription (or Contributor + User Access Administrator) | Template creates role assignments and the Catalyst project |
| Not a free-trial / capped subscription | Host alone needs 16 vCPU |
| Can create **Microsoft Entra app registrations** (tenant setting *Users can register applications* = Yes, or Entra **Application Developer** role) | Registering the Catalyst appliance creates Entra apps |
| **Azure Copilot enabled for the tenant** (admin setting) | Required by the Catalyst agent – [Manage access to Azure Copilot](https://learn.microsoft.com/azure/copilot/manage-access) |

### Roles

| Who | Role | Scope |
|---|---|---|
| Person deploying the lab | Owner | Subscription or lab RG |
| Catalyst project admin | **Azure Migrate Owner** | Project RG |
| Assessors / planners | Azure Migrate *Decide and Plan* expert role (verify exact name in **Access control (IAM)**) | Project RG |
| Migration operators | Azure Migrate *Execute* expert role (verify exact name in IAM) | Project + landing-zone RG |
| Appliance registration | Entra **Application Developer** (only if app registration is restricted) | Tenant |

Learn: *Prepare Azure accounts for Azure Catalyst by using built-in roles* – [search Learn](https://learn.microsoft.com/search/?terms=Prepare%20Azure%20accounts%20for%20Azure%20Catalyst%20built-in%20roles).

## 2. Region

- Any region where the preflight prints **READY** works. `pwsh ./scripts/Test-LabPrerequisites.ps1 -FindRegion` ranks regions for you; details and all supported sizes are in [00b](00b-regions-and-sizes.md). If the region can't host a Catalyst project, the project goes to Central US automatically.
- Planning the App Service **Managed Instance** option ([08](08-dotnet-to-appservice-copilot.md))? Supported regions are limited (East Asia, West Central US, North Europe, East US, Australia East, Central India, South India). Check:
  ```bash
  az appservice list-locations --managed-instance-enabled --sku P1v4 -o table
  ```
- Migration targets are deployed into the **landing-zone VNet** `vnet-lz-<prefix>` in the same region.

## 3. Quotas (vCPU)

Check **Subscriptions → Usage + quotas** or `az vm list-usage -l <region> -o table`.

| VM family | Minimum | Used by |
|---|---|---|
| **Standard ESv5 Family** | 16 | Hyper-V host `Standard_E16s_v5` (128 GB RAM, nested virtualization). Alternatives (AMD, v4, v6, Lite 8-vCPU / 64 GB) use other families: see [00b](00b-regions-and-sizes.md) |
| **Standard BS Family** | 2 | `hotel-legacy-phys` (`Standard_B2ms`, optional, `deployPhysicalServer`) |
| **Standard DSv5 Family** | 8–16 | Replication appliance ([06b](06b-agent-based-physical.md)) + migrated VMs ([06](06-lift-and-shift.md)) |
| DCasv5 / ECasv5 (Confidential) | 2–8 | Only if you try Confidential VM targets |
| **Total Regional vCPUs** | ≥ 48 | Peak with targets |
| SQL Managed Instance vCores | 4 (General Purpose) | [07](07-sql-to-sqlmi.md), optional |

> ⚠️ Nested virtualization requires the host VM **Security type = Standard** (not Trusted Launch). The template sets this (v6 sizes get the Gen2 image with Standard security automatically).

## 4. Register resource providers

The preflight `-Fix` does this for you. To run it on its own:

```powershell
# PowerShell (Azure CLI signed in)
./scripts/Register-ResourceProviders.ps1
```

```bash
# Bash / Cloud Shell
./scripts/register-resource-providers.sh
```

Registers the feature flag **`Microsoft.Network/AllowBringYourOwnPublicIpAddress`** first (required on many Microsoft internal / MCAPS subscriptions for *any* public IP, including Bastion's and the NAT gateway's; it can stay *Pending* for 10-15 minutes, and the script re-registers `Microsoft.Network` once it's done). Then registers `Microsoft.Migrate`, `Microsoft.OffAzure`, `Microsoft.DependencyMap`, `Microsoft.ApplicationMigration`, `Microsoft.DataReplication`, `Microsoft.RecoveryServices`, `Microsoft.HybridCompute` and the target-service providers (SQL, PostgreSQL, App Service, Container Apps, AKS, ACR, DMS, Storage Mover). The full list, with why each one is needed, is in [`scripts/lab-requirements.json`](../scripts/lab-requirements.json). `Microsoft.ServiceFabric` is **not** needed. Verify everything at once with the preflight (read-only without `-Fix`):

```bash
pwsh ./scripts/Test-LabPrerequisites.ps1 -Location YOUR_REGION     # read-only without -Fix
```

## 5. Workstation tools

| Tool | Version | Used in |
|---|---|---|
| Azure CLI `az` | latest | All docs (targets, quotas) |
| Azure Developer CLI `azd` | latest | [01](01-deploy.md) `azd up`, cleanup `azd down --purge` |
| GitHub CLI `gh` | **≥ 2.45** | Modernize CLI prerequisite ([13](13-code-insights-modernize-cli.md)) |
| VS Code + **GitHub Copilot** + **GitHub Copilot modernization** extension | latest | [08](08-dotnet-to-appservice-copilot.md), [09](09-wcf-to-aks.md), [10](10-java-to-aca.md) |
| GitHub Copilot CLI (`copilot`) + plugin `microsoft/github-copilot-modernization` | latest | [13](13-code-insights-modernize-cli.md) |
| .NET 10 SDK, JDK 21 + Maven, Docker (or `az acr build`) | latest | Building modernized apps |
| GitHub account with a **Copilot** licence | – | Copilot modernization |

You do **not** need Hyper-V locally – the nested estate runs on the Azure host, reached through **Azure Bastion**.

## 6. Cost awareness

| Item | Estimate (verify with the pricing calculator) |
|---|---|
| Hyper-V host E16s_v5 24×7 | ~US$750/month; auto-shutdown 19:00 UTC by default |
| Bastion Standard | Hourly while deployed |
| Optional targets (SQL MI, AKS, App Service, ACA, PostgreSQL, Files) | Only while deployed – delete after each scenario |
| Azure Catalyst discovery / assessment | No charge |

Tear down with `azd down --purge` (see [99 – cost cleanup](99-troubleshooting.md#cost-cleanup)).

## Checklist

- [ ] Owner on subscription; can register Entra apps
- [ ] Azure Copilot enabled for the tenant
- [ ] Host quota (16 vCPU for Full, 8 for Lite) and 2 vCPU for the physical server in the chosen region
- [ ] Preflight Step 0.2 (the `Next:` line printed by `-FindRegion`, ending in `-Fix`) prints **READY** (providers + BYOIP feature registered)
- [ ] `az`, `azd`, `gh` ≥ 2.45, VS Code + Copilot modernization installed
- [ ] Strong admin password chosen (12+ chars) **and written down**. It's stored in Key Vault secret `lab-admin-password`, but MCAPS policies can stop the portal from showing it (recover it with `./scripts/Get-LabPassword.ps1 -ResourceGroup <rg>`)

<!-- journey:footer -->

---

**✅ Done when:** the preflight Step 0.2 prints **READY** and the checklist at the end of this page is ticked.

| Previous | | Next |
|:---|:---:|---:|
| ⬅️ [Start here](START-HERE.md) | 🗺️ [Journey](START-HERE.md) | [00b – Regions and sizes](00b-regions-and-sizes.md) ➡️ |
<!-- /journey:footer -->
