# MANIFEST – ModernHotel Catalyst Lab v0.1

This file lists every file in the lab and what has and has **not** been validated yet.

> **Current status:** Bicep compiles and lints cleanly; the legacy .NET 4.8, legacy Java 8 and modern .NET 10 apps all build (and Java tests pass) in GitHub Actions. The lab has been **deployed end to end on real subscriptions**: the host bootstrap, the six nested servers, appliance discovery, assessment, business case and wave planning (stages 1–5) all work. **Wave execution (stage 6) is being validated wave by wave.** The detailed table below still records the original v0.1 review and is kept for history.

## File list (repo paths)

### Root
```text
README.md                 Deploy to Azure, architecture images, lab journey + paths, preflight (Step 0), deploy, short cost, Impact
MANIFEST.md               this file
.gitignore                ignores _import/, bin/obj, target/, .azure/, .env, dist/, *.tmp ...
.gitattributes            *.sh -> LF (required for Linux guests), *.ps1 -> CRLF
azure.yaml                azd project (infra only; no services)
```

### infra/
```text
infra/main.bicep                    entry point (params: hostVmSize, deployBastion, deployPhysicalServer, appReleaseTag, _artifactsLocation ...)
infra/main.parameters.json          azd parameter file
infra/modules/network.bicep         vnet-onprem (host, physical, replication, Bastion subnets) + vnet-lz (landing zone spokes) + NAT GW + peering
infra/modules/platform.bicep        Key Vault (+ secrets), Log Analytics, Migrate project, Recovery Services vault
infra/modules/hyperv-host.bicep     WS2022 host VM, data disk, auto-shutdown (v6 sizes: Gen2 image + NVMe + Standard security)
infra/modules/host-bootstrap.bicep  CustomScriptExtension -> scripts/host/Initialize-LabHost.ps1 -Mode Register (secrets via protectedSettings)
infra/modules/physical-server.bicep optional hotel-legacy-phys WS2016 VM + CSE
infra/modules/bastion.bicep         Azure Bastion (Standard)
infra/azuredeploy.json              compiled ARM template used by the Deploy to Azure button (generated from main.bicep; CI checks it is in sync)
infra/createUiDefinition.json       portal form for the Deploy to Azure button (Basics / VM sizes / Options; size pickers limited to the supported sizes)
```

### targets/ (deployed by the user at migration time)
```text
targets/README.md
targets/sqlmi.bicep  targets/appservice.bicep  targets/aks.bicep  targets/aca.bicep  targets/acr.bicep
targets/postgres-flex.bicep  targets/storage-files.bicep  targets/replication-appliance.bicep
```

### scripts/
```text
scripts/host/Initialize-LabHost.ps1          resumable SYSTEM-task state machine (13 phases), logs C:\Lab\logs, status C:\Lab\LAB-STATUS.md
scripts/host/LabCommon.psm1                  shared helpers (download w/ retry, VHDX build w/ image bcdboot, VM create SB off, PS Direct/SSH, smoke tests)
scripts/host/LabManifest.psd1                data-driven guest list, media URLs, release assets, smoke tests
scripts/guests/windows/Initialize-Guest.ps1  base config (RDP, WinRM, firewall, SAN OnlineAll, no BitLocker)
scripts/guests/windows/Install-HotelWeb.ps1  IIS + hotel-web-legacy.zip
scripts/guests/windows/Install-HotelSvc.ps1  IIS + WCF hotel-svc-legacy.zip
scripts/guests/windows/Install-HotelSql.ps1  SQL Server 2016 + HotelDb + hotel_app login
scripts/guests/windows/Install-HotelFiles.ps1 SMB share + sample documents
scripts/guests/linux/init-linux-guest.sh     base config (sshd, hv tools)
scripts/guests/linux/install-hotel-java.sh   Java 8 + Tomcat 9 + loyalty.war
scripts/guests/linux/install-hotel-pg.sh     PostgreSQL 14 + loyalty DB + loyalty_app role
scripts/physical/Initialize-PhysicalServer.ps1  hotel-legacy-phys bootstrap (.NET 4.8, IIS, web app in Xml mode)
scripts/Get-LabStatus.ps1                    status report (phases, VMs, heartbeat/IP, smoke tests)
scripts/Register-ReplicationProvider.ps1     silent Hyper-V replication provider install + registration with key file
scripts/Install-Collector.ps1                download/launch Catalyst Collector, export guest target CSV
scripts/Start-Lab.ps1  scripts/Stop-Lab.ps1  ordered start/stop of nested VMs
scripts/Start-HotelTraffic.ps1               read-only app traffic (task ModernHotelTraffic) so dependency analysis maps every tier
scripts/lab-requirements.json                single source of truth: providers, feature flags, supported VM sizes, wave-target checks
scripts/Test-LabPrerequisites.ps1            Step 0 preflight (READY / NOT READY), -Fix registers providers + features, -FindRegion ranks regions
scripts/Register-ResourceProviders.ps1  scripts/register-resource-providers.sh   provider + feature-flag registration (reads lab-requirements.json)
scripts/Get-LabPassword.ps1                  read lab secrets through the host (az vm run-command) when the portal can't reach Key Vault
scripts/ci/check-lab-sizes.py                CI: size lists in lab-requirements.json, azuredeploy.json and createUiDefinition.json must match
```

### app/legacy-dotnet/ (.NET Framework 4.8, packages.config, System.Web)
```text
app/legacy-dotnet/HotelLegacy.sln
app/legacy-dotnet/README.md
app/legacy-dotnet/database/hotel-db-sqlserver.sql
app/legacy-dotnet/src/HotelLegacy.Contracts/{HotelLegacy.Contracts.csproj, ContractNamespaces.cs, IReservationService.cs, IReservationRestService.cs, Properties/AssemblyInfo.cs}
app/legacy-dotnet/src/HotelLegacy.Contracts/DataContracts/{AvailabilityRequest, HealthStatus, RateQuote, ReservationDto, ReservationRequest, RoomDto, ServiceFault}.cs
app/legacy-dotnet/src/HotelLegacy.Data/{HotelLegacy.Data.csproj, HotelRepositoryFactory.cs, IHotelRepository.cs, SqlHotelRepository.cs, XmlHotelRepository.cs, Properties/AssemblyInfo.cs}
app/legacy-dotnet/src/HotelLegacy.Data/Entities/{Enums, Guest, OccupancySummary, Reservation, Room, RoomRate}.cs
app/legacy-dotnet/src/HotelLegacy.Services/{HotelLegacy.Services.csproj, DtoMapper.cs, RateCalculator.cs, ReservationService.svc, ReservationService.svc.cs, Web.config, Properties/AssemblyInfo.cs}
app/legacy-dotnet/src/HotelLegacy.Web/{HotelLegacy.Web.csproj, Web.config, packages.config, Global.asax, Global.asax.cs}
app/legacy-dotnet/src/HotelLegacy.Web/App_Data/hotel-seed.xml
app/legacy-dotnet/src/HotelLegacy.Web/App_Start/{FilterConfig, RouteConfig}.cs
app/legacy-dotnet/src/HotelLegacy.Web/Content/Site.css
app/legacy-dotnet/src/HotelLegacy.Web/Scripts/hotel-legacy.js
app/legacy-dotnet/src/HotelLegacy.Web/Controllers/{Guests, Health, Home, HotelControllerBase, Reservations, Rooms}Controller*.cs
app/legacy-dotnet/src/HotelLegacy.Web/Helpers/{LegacyContext, RatesServiceClient}.cs
app/legacy-dotnet/src/HotelLegacy.Web/Models/{DashboardViewModel, ReservationCreateViewModel}.cs
app/legacy-dotnet/src/HotelLegacy.Web/Properties/AssemblyInfo.cs
app/legacy-dotnet/src/HotelLegacy.Web/Views/{_ViewStart.cshtml, Web.config}
app/legacy-dotnet/src/HotelLegacy.Web/Views/Guests/{Index, Details}.cshtml
app/legacy-dotnet/src/HotelLegacy.Web/Views/Home/Index.cshtml
app/legacy-dotnet/src/HotelLegacy.Web/Views/Reservations/{Index, Create, Details}.cshtml
app/legacy-dotnet/src/HotelLegacy.Web/Views/Rooms/{Index, Details}.cshtml
app/legacy-dotnet/src/HotelLegacy.Web/Views/Shared/{_Layout, Error}.cshtml
```

### app/legacy-java/ (Java 8, Spring Boot 2.7 WAR, javax.*)
```text
app/legacy-java/{pom.xml, README.md, .gitignore}
app/legacy-java/database/loyalty-db-postgres.sql
app/legacy-java/src/main/java/com/modernhotel/loyalty/LoyaltyApplication.java
app/legacy-java/src/main/java/com/modernhotel/loyalty/integration/ReservationsClient.java
app/legacy-java/src/main/java/com/modernhotel/loyalty/model/{Member, PointsTransaction, Reward, Tier}.java
app/legacy-java/src/main/java/com/modernhotel/loyalty/repository/{Member, PointsTransaction, Reward}Repository.java
app/legacy-java/src/main/java/com/modernhotel/loyalty/service/{LoyaltyService, InsufficientPointsException, NotFoundException}.java
app/legacy-java/src/main/java/com/modernhotel/loyalty/web/{HomeController, LoyaltyApiController, PointsRequest, RequestLoggingFilter}.java
app/legacy-java/src/main/resources/{application.properties, schema-h2.sql, data-h2.sql, templates/index.html}
app/legacy-java/src/test/java/com/modernhotel/loyalty/LoyaltyApplicationTests.java
app/legacy-java/src/test/java/com/modernhotel/loyalty/web/LoyaltyApiControllerTests.java
```

### app/modern/ (.NET 10 "after" app, based on the old repo's app/src)
```text
app/modern/{ModernHotel.sln, README.md, docker-compose.yml, Dockerfile.api, Dockerfile.web, .dockerignore, .env.example}
app/modern/src/ModernHotel.Core/{ModernHotel.Core.csproj, DTOs/{Dashboard,Guest,Reservation,Room}Dtos.cs, Entities/{Guest,Reservation,Room}.cs}
app/modern/src/ModernHotel.Infrastructure/{ModernHotel.Infrastructure.csproj, Data/HotelDbContext.cs}
app/modern/src/ModernHotel.Infrastructure/Migrations/{20260723195626_InitialCreate.cs, 20260723195626_InitialCreate.Designer.cs, HotelDbContextModelSnapshot.cs}
app/modern/src/ModernHotel.API/{ModernHotel.API.csproj, ModernHotel.API.http, Program.cs, appsettings.json, appsettings.Development.json, Properties/launchSettings.json}
app/modern/src/ModernHotel.API/Controllers/{Guests, Reservations, Rooms, Summary}Controller.cs
app/modern/src/ModernHotel.Web/{ModernHotel.Web.csproj, Program.cs, appsettings.json, appsettings.Development.json, Properties/launchSettings.json, Services/HotelApiClient.cs}
app/modern/src/ModernHotel.Web/Controllers/{Dashboard, Guests, Reservations, Rooms}Controller.cs
app/modern/src/ModernHotel.Web/Views/{_ViewImports, _ViewStart}.cshtml
app/modern/src/ModernHotel.Web/Views/{Dashboard/Index, Guests/Index, Guests/Create, Reservations/Index, Reservations/Create, Rooms/Index}.cshtml
app/modern/src/ModernHotel.Web/Views/Shared/{_Layout.cshtml, _Layout.cshtml.css, _ValidationScriptsPartial.cshtml, Error.cshtml}
app/modern/src/ModernHotel.Web/wwwroot/{css/site.css, js/site.js}
```
> `wwwroot/lib/**` and `favicon.ico` from the old repo are intentionally **not** included; `_Layout.cshtml` and `_ValidationScriptsPartial.cshtml` load Bootstrap, jQuery and jquery-validation from the jsDelivr CDN.

### samples/import/
```text
samples/import/{README.md, estate-context.md, AzureCatalyst-import-template.csv, cmdb-servicenow-export.csv, Build-RVToolsXlsx.ps1}
samples/import/rvtools-{vInfo, vHost, vDisk, vPartition, vNetwork, vMemory, vDatastore, vSnapshot, vUSB, dvPort}.csv
```
`Build-RVToolsXlsx.ps1` assembles the CSVs into `RVTools-hotel-estate.xlsx` (requires the ImportExcel module). The xlsx is generated, not committed.

### .github/
```text
.github/workflows/build-legacy-dotnet.yml   windows-latest, msbuild; artifacts hotel-web-legacy, hotel-svc-legacy, hotel-db-sqlserver (workflow_call)
.github/workflows/build-legacy-java.yml     temurin 8 + Maven; artifacts loyalty (WAR), loyalty-db-postgres (workflow_call)
.github/workflows/build-modern.yml          .NET 10 build/test/publish -> modern-hotel-api.zip, modern-hotel-web.zip; docker build (no push)
.github/workflows/bicep-build.yml           lint + build main.bicep and targets; fails if infra/azuredeploy.json is stale
.github/workflows/release.yml               tag v* / dispatch -> runs all builds -> GitHub Release with 7 assets + SHA256SUMS.txt
.github/modernize/{README.md, config.json}
.github/modernize/rulebook/agent-rulebook.md   governance rulebook (managed identity, Key Vault, OpenTelemetry ...)
.github/skills/hotel-managed-identity/SKILL.md
.github/skills/hotel-observability/SKILL.md
```

### docs/
```text
docs/00-prereqs.md  00b-regions-and-sizes.md  01-deploy.md  02-discover-appliance.md  03-discover-collector.md  03b-discover-import.md
docs/04-assess-business-case.md  05-wave-planning.md  06-lift-and-shift.md  06b-agent-based-physical.md
docs/07-sql-to-sqlmi.md  08-dotnet-to-appservice-copilot.md  09-wcf-to-aks.md  10-java-to-aca.md
docs/11-postgres-assessment.md  12-files-to-azure-files.md  13-code-insights-modernize-cli.md
docs/14-ai-agent-foundry.md  99-troubleshooting.md  MANUAL-STEPS.md (stub)
docs/START-HERE.md (journey hub)  reference.md  index.md (docs-site home)  01b-what-happens-step-by-step.md  01c-apps-and-access.md  05b-execute-waves.md
mkdocs.yml  scripts/ci/update-docs-nav.py  scripts/ci/mkdocs_hooks.py  .github/workflows/docs.yml  (docs site)
```

## Validation status

| Area | Status | What to run / what is unproven |
|---|---|---|
| Bicep (`infra/`, `targets/`) | **Not compiled** | `az bicep build` + `az bicep lint`. API versions, Migrate project resource shape (`Microsoft.Migrate/migrateProjects`), DevTestLab auto-shutdown, Key Vault RBAC assignments and peering all unverified by compiler. `what-if` needs approval. |
| `infra/azuredeploy.json` | **Missing** | Must be generated and committed. The Deploy to Azure button and `bicep-build.yml` sync check depend on it. |
| Host bootstrap (`scripts/host/*`) | **Never executed** | PSScriptAnalyzer: no parse errors (lab-only credential-handling rules flagged). Needs a real deployment. Unproven: eval ISO / Ubuntu cloud image / qemu-img download URLs and sizes; DISM apply + image's own `bcdboot.exe` producing a bootable Gen2 VHDX; Ubuntu Gen2 boot with Secure Boot off; cloud-init NoCloud seed ISO built on host; NAT/DNS forwarding to 168.63.129.16; PowerShell Direct/SSH timing; `Compare-VM` import of the appliance VHD (zip layout of fwlink 2191848); reboot/resume of the scheduled task. |
| Guest scripts | **Never executed** | SQL Server 2016 SP3 unattended install (media URL + SP level), Tomcat 9 / OpenJDK 8 packages on Ubuntu 22.04, PostgreSQL 14 from Ubuntu repo, IIS WCF activation features on WS2016. |
| Physical server script | **Never executed** | .NET 4.8 install + reboot loop on WS2016 Azure image; release asset download. |
| Utility scripts | **Never executed** | Replication provider flags verified against Microsoft Learn (`/q /x:`, `setupdr.exe /i`, `DRConfigurator.exe /r /Friendlyname /Credentials`); Collector download link (`aka.ms/Migrate/DownloadCollector`) and package format unverified. |
| `.sh` files | **Not linted** | `shellcheck`; confirm LF endings (`.gitattributes` enforces LF). |
| app/legacy-dotnet | **Builds in CI** (GitHub Actions green) | `msbuild` / `build-legacy-dotnet.yml` on windows-latest. Unproven: .NET 4.8 targeting pack on runner, `Microsoft.Web.Infrastructure` and other package versions in packages.config, FileSystem publish profile/zip layout, WCF `webHttpBinding` REST health endpoint. |
| app/legacy-java | **Builds in CI** (GitHub Actions green) | `mvn -B package` with Temurin 8. Unproven: H2 in PostgreSQL mode for tests, Thymeleaf template, dependency overrides in pom, tests' servlet context path, WAR deploy on Tomcat 9 at `/loyalty`. |
| app/modern | **Builds** | `dotnet build` passes. `docker compose up` not tried. |
| Workflows | **Never run** | Reusable-workflow calls in `release.yml`; artifact names must match the 7 asset names. |
| Docs | Reviewed by reading only | Items marked *verify* in docs. Known conflicts called out in docs: Catalyst agent **preview vs GA**; App Service Managed Instance preview status; plan originally said SQL 2019, lab uses **SQL Server 2016** (end-of-support story). Cost numbers in README are estimates. |

### Review fixes applied (rubber-duck pass)

1. DHCP scope now `.20–.199` with exclusion `.21–.99`, so the appliance reservation (`.20`) sits inside the scope. Existing scopes are widened on resume (`LabManifest.psd1`, Network phase).
2. hotel-web / hotel-svc: `<connectionStrings>` is encrypted with `aspnet_regiis -pef` (RSA machine key) after the password is injected, and the app pool is granted access to the key container (`-pa`). Unproven: run on a real guest.
3. Disk phase is resumable. If there is no RAW disk, it reuses the largest non-boot data disk, never the Azure temp disk, and reconciles partition, format and label separately.
4. Appliance phase: if the VM exists and is Off, it re-applies CPU, memory, NIC, switch and MAC through the shared `Set-ApplianceVmConfig` before starting.
5. `Initialize-PhysicalServer.ps1`: `Log` uses `Write-Host`, so `Get-File` returns only the path.

**Known lab limitation:** hotel-java's PostgreSQL password is in plaintext in `/etc/loyalty/application.properties` (`root:tomcat 0640`, in a dir readable only by tomcat). This is acceptable for a disposable lab. The modernized target (doc 10) replaces it with managed identity / Key Vault.
