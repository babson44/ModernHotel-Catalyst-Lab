# Manual steps checklist

Everything else is automated. These steps need a human (Azure/GitHub sign-in or a portal-generated secret). Product: **Azure Catalyst** (formerly Azure Migrate).

Password everywhere: `labadmin` + the deployment password (Key Vault secret **`lab-admin-password`**; recover it with `scripts/Get-LabPassword.ps1 -ResourceGroup <rg>`).

## Required for the core demo

| # | Step | Where | Doc | ✔ |
|---|---|---|---|---|
| 1 | Enable **Azure Copilot** for the tenant (Catalyst agent prerequisite) | Azure portal admin settings – [Manage access](https://learn.microsoft.com/azure/copilot/manage-access) | [00](00-prereqs.md) | ☐ |
| 2 | Run the preflight: providers, BYOIP feature, region, VM size, quota | Cloud Shell: 0.1 `pwsh ./scripts/Test-LabPrerequisites.ps1 -FindRegion`, 0.2 run the `Next:` line it prints (ends in `-Fix`) until **READY** | [README Step 0](../README.md#0-run-the-preflight-about-5-minutes-do-not-skip), [00b](00b-regions-and-sizes.md) | ☐ |
| 3 | Deploy the lab and wait for `Finalize` | Deploy button / `azd up`; `C:\Lab\LAB-STATUS.md` | [01](01-deploy.md) | ☐ |
| 4 | Generate the **project key** (Hyper-V appliance) | Catalyst → Discover → Yes, with Hyper-V | [02 §A](02-discover-appliance.md#a-generate-the-project-key-azure-portal) | ☐ |
| 5 | Appliance **OOBE**: licence + Administrator password | Hyper-V Manager on host → `azmigrate-appliance` | [02 §B](02-discover-appliance.md#b-finish-the-appliance-oobe) | ☐ |
| 6 | Paste project key + **device-code sign-in** | `https://192.168.10.20:44368` (sign in as `192.168.10.20\Administrator`) | [02 §C](02-discover-appliance.md#c-register-the-appliance) | ☐ |
| 7 | Add Hyper-V host **192.168.10.1** credentials | Appliance config manager | [02 §D](02-discover-appliance.md#d-add-the-hyper-v-host) | ☐ |
| 8 | Add guest credentials (`winguests`, `linuxguests`, `pgauth` = `catalyst_discovery`) + start discovery | Appliance config manager | [02 §E](02-discover-appliance.md#e-add-guest-credentials-software-inventory-sql-web-apps-dependencies) | ☐ |
| 9 | Create the **application** `GrandAzureHotel`, one **assessment** and the **business case** | Discover → Applications · Plan → Assessments · Decide → Business case | [04](04-assess-business-case.md) | ☐ |
| 10 | Download the replication **key file** and register the host | Manage → Server replication → Start replication → `Register-ReplicationProvider.ps1 -KeyFilePath` → *Finalize registration* | [06 §A–B](06-lift-and-shift.md#a-one-time-setup-create-the-replication-resources-portal) | ☐ |

## Optional scenarios

| # | Step | Doc | ✔ |
|---|---|---|---|
| 11 | Install the **Collector** on the host, discover, export ZIP, import into a **new** project | [03](03-discover-collector.md) | ☐ |
| 12 | Upload sample import files (CSV / RVTools / CMDB + context) | [03b](03b-discover-import.md) | ☐ |
| 13 | Commit a **wave plan** (app-centric: Wave0-Pilot … Wave3-Rehost) | [05](05-wave-planning.md) | ☐ |
| 13b | Per wave: `Deploy-WaveTargets.ps1 -Wave N`, **Configure parameters**, **Start execution**, approve steps | [05b](05b-execute-waves.md) | ☐ |
| 14 | Set up the **replication appliance** (DRInstaller.ps1 + appliance key), add `hotel-legacy-phys`, push-install the **Mobility service** | [06b](06b-agent-based-physical.md) | ☐ |
| 15 | Deploy optional targets (`Deploy-WaveTargets.ps1` or `targets/*.bicep`) – **SQL MI takes 4–6 h**, start early | [07](07-sql-to-sqlmi.md)–[12](12-files-to-azure-files.md), [targets/README.md](../targets/README.md) | ☐ |
| 16 | Recreate `hotel_app` login on SQL MI and update `Web.config` connection strings | [07](07-sql-to-sqlmi.md) | ☐ |
| 17 | Sign in to **GitHub Copilot** in VS Code; install **GitHub Copilot modernization** | [08](08-dotnet-to-appservice-copilot.md) | ☐ |
| 18 | Register the **Storage Mover agent**: `ssh admin@<agent IP>` (printed by the script) → change password → **4) Register** (device-code sign-in). VM, Key Vault and SMB secrets are created by `Deploy-WaveTargets.ps1 -Wave 0` | [12 §D](12-files-to-azure-files.md#d-register-the-agent) | ☐ |
| 19 | **Code insights**: create the GitHub connection in Catalyst (and handle the report issue / config file) | [13](13-code-insights-modernize-cli.md#part-1--code-insights-in-catalyst) | ☐ |
| 20 | Modernize CLI: `gh auth login` (gh ≥ 2.45), set `portfolio_url`, `modernize rulebook create` | [13](13-code-insights-modernize-cli.md#part-2--modernize-cli) | ☐ |
| 21 | Create a **Foundry project**, model deployment, Entra auth on the API, and the *Grand Azure Concierge* agent | [14](14-ai-agent-foundry.md) | ☐ |

## End of day

| Step | ✔ |
|---|---|
| Delete optional targets you no longer need (SQL MI, AKS, App Service Pv4, PostgreSQL…) | ☐ |
| Run `Stop-Lab.ps1` or let auto-shutdown (19:00 UTC) stop the host | ☐ |
| When finished for good: disable replication, `azd down --purge`, delete appliance Entra apps – see [99](99-troubleshooting.md#cost-cleanup) | ☐ |
