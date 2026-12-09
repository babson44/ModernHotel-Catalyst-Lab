# HotelLegacy — the "before" app (.NET Framework 4.8)

`app/legacy-dotnet` is the **intentionally legacy** line-of-business app for the *Grand Azure Hotel*. It is the workload that the lab discovers, assesses and migrates with **Azure Catalyst (formerly Azure Migrate)**, and it is the code base that GitHub Copilot app modernization later upgrades to modern .NET. The patterns below are old on purpose — please don't "fix" them here; they are the modernization exercise.

It uses the same seed data as the modern app (`app/modern`): 10 rooms, 15 guests, 20 reservations, centred on business date **2025-07-23** (60 % occupancy).

## Solution layout

```text
app/legacy-dotnet/
├── HotelLegacy.sln
├── database/
│   └── hotel-db-sqlserver.sql          # idempotent schema + seed + dbo.usp_GetOccupancy (SQL Server 2016)
└── src/
    ├── HotelLegacy.Contracts/          # class library: WCF [ServiceContract]s + [DataContract] DTOs
    ├── HotelLegacy.Data/               # class library: ADO.NET (SqlClient) + XML repositories, factory
    ├── HotelLegacy.Services/           # WCF service web app: ReservationService.svc (SOAP + REST/JSON)
    └── HotelLegacy.Web/                # ASP.NET MVC 5 web app: dashboard, rooms, guests, reservations
```

| Project | Type | Key contents |
| --- | --- | --- |
| `HotelLegacy.Contracts` | Class library | `IReservationService` (SOAP: `GetRooms`, `GetRateQuote`, `GetReservations`, `CreateReservation`, `Health`), `IReservationRestService` (`[WebGet]`/`[WebInvoke]` JSON), DTOs `RoomDto`, `RateQuote`, `ReservationDto`, `ReservationRequest`, `AvailabilityRequest`, `HealthStatus`, `ServiceFault` |
| `HotelLegacy.Data` | Class library | `IHotelRepository`, `SqlHotelRepository` (parameterised `SqlCommand`), `XmlHotelRepository` (read-only, `App_Data/hotel-seed.xml`), `HotelRepositoryFactory` (picks by `HotelDataMode`) |
| `HotelLegacy.Services` | WCF web application | `ReservationService.svc`, `RateCalculator` (base rate by room type, weekend uplift, length-of-stay discount), `DtoMapper` |
| `HotelLegacy.Web` | ASP.NET MVC 5 web application | `Home` (occupancy, arrivals, revenue), `Rooms`, `Guests`, `Reservations` (list/create with live WCF rate quote), `Health` (`GET /health`) |

## Legacy characteristics (modernization opportunities)

These are deliberate and are what GitHub Copilot modernization / the assessment should find:

1. **.NET Framework 4.8** on **Windows Server 2016 + IIS** — no cross-platform hosting, no containers.
2. **Non-SDK ("old-style") `.csproj`** files with explicit `<Compile Include>` lists, `ToolsVersion="15.0"`, and web application project type GUIDs importing `Microsoft.WebApplication.targets`.
3. **`packages.config`** + `..\..\packages\...` `HintPath` references instead of `PackageReference`.
4. **`System.Web`** everywhere: `Global.asax`, `HttpApplication`, MVC 5, `Web.config` + `Views/Web.config` Razor configuration, binding redirects.
5. **WCF** (`basicHttpBinding` SOAP + `webHttpBinding` REST) — not supported on modern .NET server-side; candidates are ASP.NET Core minimal APIs / gRPC or CoreWCF. The REST endpoint returns WCF-style `"\/Date(...)\/"` dates.
6. **`ChannelFactory<T>` created per call** in `RatesServiceClient`, synchronous, with hand-rolled timeouts and fallback.
7. **Raw ADO.NET** with `System.Data.SqlClient` (not `Microsoft.Data.SqlClient`, no EF Core), hand-written mapping, an **N+1 query** pattern when checking room availability, and a legacy stored procedure `dbo.usp_GetOccupancy`.
8. **Static service locator over `HttpContext.Current`** (`Helpers/LegacyContext.cs`) caching the repository in `HttpContext.Items`; no dependency injection.
9. **InProc `Session`** state for the "last viewed room" (breaks scale-out / multi-instance hosting).
10. **Synchronous I/O** in controllers (no `async`/`await`).
11. **`ConfigurationManager`** + `appSettings` for everything; connection string with SQL authentication in `Web.config` (placeholder only — the real password is injected by the installer).
12. **`System.Diagnostics.Trace`** logging instead of structured logging / Application Insights.
13. **Front end from CDNs**: Bootstrap **3.4.1** and jQuery **1.12.4**; no bundling.
14. **SQL Server 2016** database — out of extended support, a Catalyst assessment finding.

There are **no real secrets** in the repository and all SQL is parameterised.

## Configuration

`src/HotelLegacy.Web/Web.config` (and `src/HotelLegacy.Services/Web.config` where applicable):

| Key | Where | Default | Meaning |
| --- | --- | --- | --- |
| `HotelDb` | `connectionStrings` | `Data Source=hotel-sql.modernhotel.lab;Initial Catalog=HotelDb;User ID=hotel_app;Password=__HOTEL_SQL_APP_PASSWORD__;` | SQL Server connection (provider `System.Data.SqlClient`). The installer replaces `__HOTEL_SQL_APP_PASSWORD__`. |
| `HotelDataMode` | `appSettings` | `Sql` | `Sql` = read/write against `HotelDb`; `Xml` = **read-only reporting mode** from `~/App_Data/hotel-seed.xml` (create actions disabled, banner shown). |
| `RatesServiceUrl` | `appSettings` (Web) | `http://hotel-svc.modernhotel.lab/ReservationService.svc` | SOAP endpoint used for live rate quotes. If unreachable the web app falls back to rack rate × nights and shows a warning. |
| `HotelName` | `appSettings` | `Grand Azure Hotel` | Display name. |
| `BusinessDate` | `appSettings` (Web) | `2025-07-23` | "Today" for the dashboard so the seed data always looks live. Remove to use the real date. |
| `HotelSeedXmlPath` | `appSettings` (optional) | *(unset)* | Override the XML seed path; defaults to `App_Data\hotel-seed.xml`. |

## Endpoints

| URL | Returns |
| --- | --- |
| `http://hotel-web.modernhotel.lab/` | Dashboard |
| `http://hotel-web.modernhotel.lab/health` | `200 OK mode=Sql app=HotelLegacy.Web` (plain text, no DB call) |
| `http://hotel-web.modernhotel.lab/health?deep=true` | Also queries the database; `503 DEGRADED ...` on failure |
| `http://hotel-svc.modernhotel.lab/ReservationService.svc` (`?wsdl`) | SOAP service + WSDL (basicHttpBinding) |
| `http://hotel-svc.modernhotel.lab/ReservationService.svc/rest/health` | `{"status":"OK","service":"HotelLegacy.Services","dataMode":"Sql",...}` |
| `http://hotel-svc.modernhotel.lab/ReservationService.svc/rest/rooms` | Rooms as JSON |
| `http://hotel-svc.modernhotel.lab/ReservationService.svc/rest/help` | WCF REST help page |

## How the lab deploys it

| Machine | What runs | Mode |
| --- | --- | --- |
| `hotel-web` (Hyper-V guest, WS2016, 192.168.10.11) | `hotel-web-legacy.zip` in IIS on port 80 | `Sql` |
| `hotel-svc` (Hyper-V guest, WS2016, 192.168.10.12) | `hotel-svc-legacy.zip` in IIS on port 80 | `Sql` |
| `hotel-sql` (Hyper-V guest, SQL Server 2016) | `hotel-db-sqlserver.sql`, then the installer creates the `hotel_app` login/user | — |
| `hotel-legacy-phys` (Azure VM acting as a "physical" server, `HOTEL-PHYS01`) | `hotel-web-legacy.zip` in IIS | `Xml` (read-only reporting) |

The installer downloads the release assets from `https://github.com/babson44/ModernHotel-Catalyst-Lab/releases/download/<tag>/<asset>`, unzips them into the IIS site root, replaces `__HOTEL_SQL_APP_PASSWORD__` and (for `hotel-legacy-phys`) sets `HotelDataMode` to `Xml`. The SQL script creates no logins or users.

## Build locally

Requires Visual Studio 2019/2022 (or Build Tools) with the **ASP.NET and web development** workload and the .NET Framework 4.8 developer pack.

```powershell
cd app\legacy-dotnet
nuget restore HotelLegacy.sln
msbuild HotelLegacy.sln /p:Configuration=Release
```

To run it, open the solution in Visual Studio and start `HotelLegacy.Web` (IIS Express). Without a SQL Server, set `HotelDataMode` to `Xml` in `src\HotelLegacy.Web\Web.config`.

## CI / release assets

[`.github/workflows/build-legacy-dotnet.yml`](../../.github/workflows/build-legacy-dotnet.yml) runs on `windows-latest` (also callable via `workflow_call` from `release.yml`). Each web project is published to a folder with:

```powershell
$sol = "$env:GITHUB_WORKSPACE\app\legacy-dotnet"
msbuild app\legacy-dotnet\src\HotelLegacy.Web\HotelLegacy.Web.csproj `
  /p:Configuration=Release /p:DeployOnBuild=true /p:DeployDefaultTarget=WebPublish `
  /p:WebPublishMethod=FileSystem /p:PublishUrl=$env:RUNNER_TEMP\publish\web `
  /p:DeleteExistingFiles=true "/p:SolutionDir=$sol\"
```

(and the same for `HotelLegacy.Services` into `publish\svc`). The workflow verifies the published files and binding redirects, zips the folders with contents at the zip root, and uploads three artifacts:

| Artifact | File |
| --- | --- |
| `hotel-web-legacy` | `hotel-web-legacy.zip` |
| `hotel-svc-legacy` | `hotel-svc-legacy.zip` |
| `hotel-db-sqlserver` | `hotel-db-sqlserver.sql` |
