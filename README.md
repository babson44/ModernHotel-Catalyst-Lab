# ModernHotel Catalyst Lab

[![Deploy to Azure](https://aka.ms/deploytoazurebutton)](https://portal.azure.com/#create/Microsoft.Template/uri/https%3A%2F%2Fraw.githubusercontent.com%2Fbabson44%2FModernHotel-Catalyst-Lab%2Fmain%2Finfra%2Fazuredeploy.json/createUIDefinitionUri/https%3A%2F%2Fraw.githubusercontent.com%2Fbabson44%2FModernHotel-Catalyst-Lab%2Fmain%2Finfra%2FcreateUiDefinition.json)
[![Visualize](https://raw.githubusercontent.com/Azure/azure-quickstart-templates/master/1-CONTENTS/images/visualizebutton.svg?sanitize=true)](http://armviz.io/#/?load=https%3A%2F%2Fraw.githubusercontent.com%2Fbabson44%2FModernHotel-Catalyst-Lab%2Fmain%2Finfra%2Fazuredeploy.json)
[![Bicep build](https://github.com/babson44/ModernHotel-Catalyst-Lab/actions/workflows/bicep-build.yml/badge.svg)](https://github.com/babson44/ModernHotel-Catalyst-Lab/actions/workflows/bicep-build.yml)
[![Release](https://github.com/babson44/ModernHotel-Catalyst-Lab/actions/workflows/release.yml/badge.svg)](https://github.com/babson44/ModernHotel-Catalyst-Lab/actions/workflows/release.yml)
[![Docs site](https://img.shields.io/badge/docs-lab%20guide-0078d4)](https://babson44.github.io/ModernHotel-Catalyst-Lab/)
[![Traffic dashboard](https://img.shields.io/badge/traffic-dashboard-blue)](metrics/DASHBOARD.md)

A **one-click, simulated on-premises hotel estate** in Azure, built to be **discovered, assessed, planned, migrated and modernized with Azure Catalyst** (the evolution of Azure Migrate announced at Ignite, Nov 2026) and **GitHub Copilot modernization**. The lab ends with a **Microsoft Foundry AI agent** running on top of the modernized hotel API.

A Windows Server 2022 Azure VM runs **nested Hyper-V**. Inside it, a data-driven bootstrap builds six legacy "on-prem" guests (Windows Server 2016 + SQL Server 2016, Ubuntu 22.04), installs prebuilt legacy apps from this repo's GitHub Releases, and pre-stages the **Azure Migrate/Catalyst Hyper-V appliance**. An optional small Azure VM plays the role of a **physical server** for the agent-based migration path.

> **Status:** deployment, discovery, assessment and wave planning have been run end to end on a real subscription.
> Wave execution (stage 6) is being validated wave by wave. [MANIFEST.md](MANIFEST.md) tracks exactly what has been
> tested, and [99 Troubleshooting](docs/99-troubleshooting.md) lists the known issues and fixes.

**📘 New here? Read the lab as a website: [babson44.github.io/ModernHotel-Catalyst-Lab](https://babson44.github.io/ModernHotel-Catalyst-Lab/)**,
or start with **[docs/START-HERE.md](docs/START-HERE.md)** on GitHub. Both have the same content.

---

## Architecture

**1. What the Deploy to Azure button creates** (and where each app lands after migration):

![Azure architecture: resource group, on-premises VNet with Bastion, Hyper-V host and physical server, landing-zone VNet with migration targets, shared services](docs/images/architecture-azure.png)

**2. Inside the Hyper-V host**, your simulated on-premises datacenter: six hotel servers on the LabNAT network plus the Catalyst appliance:

![Inside the nested Hyper-V host: host services, LabNAT switch, web/app/data tiers, Catalyst appliance and the Azure target for each server](docs/images/architecture-onprem.png)

**3. How it moves to Azure**: four app-centric migration waves, what each one moves, who moves it (Catalyst or you with GitHub Copilot) and the command that creates its targets ([05](docs/05-wave-planning.md), [05b](docs/05b-execute-waves.md)):

![Migration waves: Wave 0 files to Azure Files, Wave 1 loyalty app and PostgreSQL to Container Apps and Flexible Server, Wave 2 web, WCF and SQL to App Service, AKS and SQL MI, Wave 3 rehost to Azure VM](docs/images/wave-plan.png)

A text (Mermaid) version, the list of what gets deployed now vs. later, and all 15 scenarios: [Reference](docs/reference.md).

---

## The lab journey

The lab has **7 stages**. You don't have to do all of them: pick a path below. The full map, with what you can do
in parallel while you wait and a checklist of every manual step, is in **[Start here](docs/START-HERE.md)**.

![The lab journey in 7 stages: prepare, deploy, discover, assess, plan waves, migrate and modernize, code at scale and AI](docs/images/lab-journey.png)

### Choose your path

| Path | What you'll show | Stages | Hands-on | Needs the lab? |
|---|---|---|---|---|
| 🔍 **A. Discover and assess** | Inventory, dependency map, assessments, end-of-support business case | 1 → 4 | ~3 h over 1–2 days | Yes |
| 🚚 **B. Full migration** | Path A + wave plan + four real migration waves | 1 → 6 | ~1.5 days over 3–4 days | Yes |
| 🤖 **C. Copilot modernization** | GitHub Copilot upgrades the legacy .NET and Java code with a company rulebook | 7 | 1–5 h | **No** |
| 🧠 **D. AI agent** | A Foundry agent that books rooms through the modernized API | 7 | ~1 h | **No** |

**Usual full demo:** A + C while the lab boots, then B, then D. → [See the stages and what runs in parallel](docs/START-HERE.md#the-7-stages)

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

### 4. Follow the journey

From here on, follow **[Start here](docs/START-HERE.md)**: pick your path and work through the stages. Every guide
starts with a bar showing where you are and ends with **✅ Done when** and a **Next** link. The steps that need a
human (portal keys, device-code sign-ins, tenant settings) are in the [checklist](docs/START-HERE.md#checklist).

---

## Cost

The always-on lab costs roughly **$1.50–2.50 per running hour** (host VM, Bastion, NAT Gateway; pay-as-you-go
estimate for a US region). The host **shuts down at 19:00 UTC** every day. Migration targets are created only when you
need them; **SQL MI is by far the most expensive**, so delete it as soon as Wave 2 is done. Delete everything with
`azd down --purge` or by deleting the resource group. Details: [Reference › Cost](docs/reference.md#cost-estimate).

## More

* **[Start here](docs/START-HERE.md)**: the journey, paths, parallel work and checklist
* **[Reference](docs/reference.md)**: what gets deployed, all scenarios, every guide, repository layout, [security notes](docs/reference.md#security-notes)
* **[99 Troubleshooting](docs/99-troubleshooting.md)** · **[MANIFEST](MANIFEST.md)**: what has been validated

---

## Impact

Repository traffic (views and clones) is collected daily by the `traffic-snapshot` workflow.

[![Traffic dashboard](https://img.shields.io/badge/traffic-dashboard-blue)](metrics/DASHBOARD.md) → see **[metrics/DASHBOARD.md](metrics/DASHBOARD.md)** for the history.

## Contributing

Issues and pull requests are welcome. Before opening a PR that touches `infra/`, run `az bicep build --file infra/main.bicep --outfile infra/azuredeploy.json` and commit the result; the **Bicep build** workflow fails if they're out of sync.
