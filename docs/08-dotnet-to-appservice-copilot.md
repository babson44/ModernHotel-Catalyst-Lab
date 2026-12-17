# 08 – ASP.NET MVC 5 (.NET Framework 4.8) → App Service with GitHub Copilot modernization

<!-- journey:header -->
<sub>🗺️ [Journey](START-HERE.md) › [1 Prepare](00-prereqs.md) › [2 Deploy](01-deploy.md) › [3 Discover](02-discover-appliance.md) › [4 Assess](04-assess-business-case.md) › [5 Plan waves](05-wave-planning.md) › **6 Migrate** › [7 Code and AI](13-code-insights-modernize-cli.md)</sub>

| Stage | Needed for | Who | ⏳ Meanwhile you can |
|---|---|---|---|
| **6 Migrate** | 🟢 Deep dive for **Wave 2** · paths B, C (the code part needs no lab) | 👤 You + GitHub Copilot | The Copilot upgrade can start while the lab is still booting |
<!-- /journey:header -->

> **Goal:** use the Catalyst **web app assessment** of `hotel-web`, then let **GitHub Copilot modernization** upgrade `HotelLegacy.Web` from .NET Framework 4.8 / MVC 5 to **.NET 10**, following the company **rulebook** and custom **skills**, and deploy to **App Service**. Alternative: lift-and-improve to **App Service Managed Instance** without code changes.
> **Time:** 60–90 min.
> **Product:** Azure Catalyst (formerly Azure Migrate) + GitHub Copilot modernization.

## Feature status

| Capability | Status |
|---|---|
| Catalyst web app assessment (ASP.NET → App Service) | GA |
| GitHub Copilot modernization for .NET (VS Code) | GA |
| App Service **Managed Instance** | **GA in select regions** per Learn (the lab plan said *preview* – status changed; verify) |
| Copilot modernization target `AppServiceManagedInstance.Windows` | GA in VS Code (Visual Studio: Insiders first) |

## Prerequisites

- Discovery + web app assessment ([02](02-discover-appliance.md), [04 §D](04-assess-business-case.md#d-read-the-assessment)).
- VS Code, GitHub Copilot, **GitHub Copilot modernization** extension, .NET 10 SDK ([00](00-prereqs.md#5-workstation-tools)).
- A fork/clone of this repo; source in **`app/legacy-dotnet`**. Reference "after" result: **`app/modern`**.
- Optional: SQL MI from [07](07-sql-to-sqlmi.md) (otherwise the modernized app can run in `Xml` mode / local DB for the demo).

## Steps

### A. Read the Catalyst assessment

**Plan → Assessments** → `asmtgrandazurehotel` → hotel-web (or **Discover → Web apps** → hotel-web) → assessment details: target **Azure App Service**, readiness, issues (e.g. Windows-only dependencies, config in `Web.config`). Keep this tab open as the "why".

### B. Assess the code with Copilot

1. `git checkout -b modernize/hotel-web` and open `app/legacy-dotnet` in VS Code.
2. Open the **GitHub Copilot modernization** view (or Copilot Chat in *Agent* mode) → **Start assessment** (labels may differ – verify).
3. Target: **Azure App Service** (or `AppServiceManagedInstance.Windows` for option F).
4. Review the report: .NET Framework 4.8 → .NET 10 upgrade, `System.Web` MVC 5 → ASP.NET Core MVC, `Web.config` → `appsettings.json`, `System.Data.SqlClient` → `Microsoft.Data.SqlClient`, WCF client to `hotel-svc`.

### C. Apply the company rules

The repo ships governance assets the agent should follow:

| File | Purpose |
|---|---|
| `.github/modernize/rulebook/agent-rulebook.md` | Company rules (naming, security, target versions) |
| `.github/modernize/config.json` | Modernize settings (portfolio URL etc.) |
| `.github/skills/hotel-observability/SKILL.md` | Add OpenTelemetry / Application Insights the "hotel way" |
| `.github/skills/hotel-managed-identity/SKILL.md` | Passwordless SQL/Key Vault with managed identity |

Prompt example in Copilot Chat:
```text
Upgrade HotelLegacy.Web to .NET 10 ASP.NET Core MVC following .github/modernize/rulebook/agent-rulebook.md.
Use the hotel-managed-identity and hotel-observability skills. Keep routes, views and the /health endpoint.
```

### D. Upgrade

1. Let the agent run the **upgrade plan** (project file → SDK-style, `net10.0`, packages, controllers/views, configuration, DI).
2. Accept/iterate on changes; the agent builds and fixes errors in a loop. Run locally: `dotnet run` → `/health` returns `OK`.
3. Compare with `app/modern` (the reference .NET 10 result) – same seed data: 10 rooms, 15 guests, 20 reservations, "Grand Azure Hotel".
4. Commit.

### E. Deploy to App Service

```bash
az deployment group create -g <rg> -f targets/appservice.bicep -p namePrefix=<prefix>   # see targets/README.md
dotnet publish -c Release -o out
cd out && zip -r ../web.zip . && cd ..
az webapp deploy -g <rg> -n <web-app-name> --src-path web.zip --type zip
```

- VNet integration uses `snet-appsvc-integration` so the app reaches SQL MI privately.
- Passwordless SQL: enable the app's managed identity, set an Entra admin on the MI, then `CREATE USER [<web-app-name>] FROM EXTERNAL PROVIDER; ALTER ROLE db_datareader ADD MEMBER [<web-app-name>]; ALTER ROLE db_datawriter ADD MEMBER [<web-app-name>];` and use `Authentication=Active Directory Managed Identity` in the connection string.

📸 *Screenshot placeholder: VS Code modernization pane showing upgrade tasks completed; browser on `https://<app>.azurewebsites.net/health`.*

### F. Alternative – App Service Managed Instance (no rewrite)

For apps that can't be rewritten (COM, registry, MSI, drive mappings):

1. Region must support it (East Asia, West Central US, North Europe, East US, Australia East, Central India, South India): `az appservice list-locations --managed-instance-enabled --sku P1v4`.
2. Deploy `targets/appservice.bicep` in **Managed Instance (Pv4)** mode (parameter in [targets/README.md](../targets/README.md)).
3. In Copilot modernization choose target **`AppServiceManagedInstance.Windows`** → assess → deploy. Or zip-deploy the release asset `hotel-web-legacy.zip` as-is (.NET Framework 4.8 is preinstalled).
4. Use plan-level features as needed: install scripts (PowerShell, from Storage via managed identity), Key Vault registry adapters, drive mapping to Azure Files, RDP via Bastion for diagnostics.

Limits: Windows only, **Pv4/Pmv4 only**, no domain join/Kerberos, web apps only.

## Shortcut (no code changes)

Don't want to run the Copilot upgrade yourself? Deploy the ready-made .NET 10 front end from `app/modern` with one command. It is the same result the Copilot path aims for, already done for you.

**Before you start**

- Wave 2 targets exist: `./scripts/Deploy-WaveTargets.ps1 -ResourceGroup <rg> -Wave 2` (or `targets/appservice.bicep`, `targets/aks.bicep`, `targets/sqlmi.bicep`, `targets/acr.bicep`).
- The modern API is already running on AKS – see the shortcut in [09](09-wcf-to-aks.md#shortcut-no-code-changes). The web app is only a front end; all data comes from the API.
- Azure CLI signed in (`az login`). The .NET 10 SDK is optional (see `-UseRelease` below).

```powershell
.\scripts\Deploy-ModernApps.ps1 -ResourceGroup <rg> -App web
# or both in one go (API first, then web):
.\scripts\Deploy-ModernApps.ps1 -ResourceGroup <rg> -App all
```

What the script does (safe to re-run):

1. Finds the web app `app-<prefix>-web-...` and switches its runtime to **.NET 10** (`az webapp config set --net-framework-version v10.0`). The bicep creates it for .NET Framework 4.8.
2. Sets `HotelApi__BaseUrl` to the API's internal load-balancer address, for example `http://10.x.x.x/`. The web app reaches that private IP through its VNet integration (`snet-appsvc-integration`).
3. Builds `ModernHotel.Web` with `dotnet publish` and zip-deploys it (`az webapp deploy --type zip`, signed in with Entra – basic auth stays off).
4. Waits for `https://<app>.azurewebsites.net/health` and prints the URL.

| Option | Use it when |
|---|---|
| `-UseRelease` | You have no .NET 10 SDK: the script downloads `modern-hotel-web.zip` from the latest GitHub release instead. |
| `-ApiBaseUrl http://<address>/` | The API runs somewhere else. |
| `-Subscription <id>` / `-NamePrefix <prefix>` | You used a different subscription or prefix for the targets. |

**What it proves:** the modernized front end runs on App Service (.NET 10), talks privately to the containerized API, and no password is stored anywhere.

**What it skips:** the Copilot assessment, the upgrade plan and the code changes (steps A–E). The App Service **Managed Instance** plan (step F) has no VNet integration, so it cannot reach the private API – keep `appservice.bicep` in its default `planMode=Standard` (Premium v3) for the shortcut.

## Cleanup / cost

Delete the App Service plan (Pv4 Managed Instance plans are relatively expensive) – `az appservice plan delete`.

## Learn

- [GitHub Copilot modernization for .NET – overview](https://learn.microsoft.com/dotnet/azure/migration/appmod/overview) · [Quickstart](https://learn.microsoft.com/dotnet/azure/migration/appmod/quickstart) · [Deploy to Azure](https://learn.microsoft.com/dotnet/azure/migration/appmod/deploy)
- [Managed Instance on Azure App Service](https://learn.microsoft.com/azure/app-service/overview-managed-instance) *(verified)*
- [Web app assessment in Catalyst](https://learn.microsoft.com/azure/migrate/concepts-azure-webapps-assessment-calculation)

<!-- journey:footer -->

---

**✅ Done when:** the upgraded web app runs on App Service.

| Previous | | Next |
|:---|:---:|---:|
| ↩️ [Back to Wave 2](05b-execute-waves.md#wave-2) | 🗺️ [Journey](START-HERE.md) | [09 – WCF → AKS (Wave 2)](09-wcf-to-aks.md) ➡️ |
<!-- /journey:footer -->
