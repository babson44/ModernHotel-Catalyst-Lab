# Grand Azure Hotel — modernized app (`app/modern`)

This is the **"after" state** of the Grand Azure Hotel: the .NET 10 ASP.NET Core version of the
hotel management system that the lab's legacy workloads are modernized into. It is also the
**target API for the AI agent** built in [docs/14-ai-agent-foundry.md](../../docs/14-ai-agent-foundry.md)
(Microsoft Foundry): the agent calls the REST endpoints listed below as its tools.

> **Status:** this code has not been compiled or run by its author. Treat it as unvalidated until the
> repository CI builds it (`dotnet build app/modern/ModernHotel.sln`).

## Projects

| Project | Purpose |
|---|---|
| `src/ModernHotel.Core` | Entities (`Room`, `Guest`, `Reservation`) and DTO records |
| `src/ModernHotel.Infrastructure` | EF Core `HotelDbContext` (SQL Server), migrations and seed data (10 rooms, 15 guests, 20 reservations) |
| `src/ModernHotel.API` | REST API (controllers, Swagger in Development, health checks) |
| `src/ModernHotel.Web` | MVC front end that calls the API through `HotelApiClient` |

All projects target `net10.0`.

## Run locally

### Option A — `dotnet run` (SQL Server LocalDB on Windows)

`appsettings.Development.json` points the API at `(localdb)\mssqllocaldb`, database `GrandAzureHotel`
(Windows authentication). The database is created, migrated and seeded on first start.

```powershell
cd app/modern
dotnet run --project src/ModernHotel.API   # http://localhost:5237  (Swagger: /swagger)
dotnet run --project src/ModernHotel.Web   # http://localhost:5205  (second terminal)
```

To use another SQL Server, override the connection string without editing files:

```powershell
$env:ConnectionStrings__HotelDb = "Server=myserver;Database=GrandAzureHotel;Trusted_Connection=True;TrustServerCertificate=True"
```

### Option B — Docker Compose (API + Web + SQL Server 2022)

```bash
cd app/modern
cp .env.example .env        # set MSSQL_SA_PASSWORD to a strong password; .env must never be committed
docker compose up --build
```

- Web: <http://localhost:5205>
- API: <http://localhost:5237> (Swagger at `/swagger`, because compose runs the API as `Development`)
- SQL Server: `localhost,14333` (user `sa`, password from your `.env`)

Images can also be built on their own (build context is `app/modern`):

```bash
docker build -f Dockerfile.api -t modern-hotel-api .
docker build -f Dockerfile.web -t modern-hotel-web .
```

Both images listen on port **8080** and run as the non-root `app` user.

## Configuration

Every key can be set in `appsettings*.json` or through an environment variable (`:` becomes `__`).

| Key | App | Default | Notes |
|---|---|---|---|
| `ConnectionStrings:HotelDb` | API | empty (LocalDB in Development) | **Required.** The API refuses to start without it. Never commit passwords: use env vars, App Service settings or Key Vault references. |
| `Database:MigrateOnStartup` | API | `true` | Apply EF Core migrations and seed data at startup. Failures are logged and rethrown, so the app fails fast. Retries 10× (3 s apart) while the database starts. |
| `Cors:AllowedOrigins` | API | `[]` | Array of origins allowed for browser cross-origin calls (e.g. `Cors__AllowedOrigins__0=https://myweb.azurewebsites.net`). Empty = no cross-origin access. The Web app calls the API server-side and does not need CORS. |
| `HotelApi:BaseUrl` | Web | empty (`http://localhost:5237/` in Development) | **Required.** Base URL of the API. The legacy key `ApiBaseUrl` is still honoured. |
| `APPLICATIONINSIGHTS_CONNECTION_STRING` | both | unset | When set (environment variable), OpenTelemetry traces, metrics and logs are exported to Application Insights via Azure Monitor. |
| `ASPNETCORE_ENVIRONMENT` | both | `Production` | `Development` enables Swagger (API) and the developer exception page (Web). |

### Azure SQL with Managed Identity (passwordless)

`Microsoft.Data.SqlClient` supports Microsoft Entra authentication natively, so no code change is needed:

```text
Server=tcp:<server>.database.windows.net,1433;Database=GrandAzureHotel;Authentication=Active Directory Default;Encrypt=True;
```

Give the App Service or Container App a managed identity and create a contained database user for it
(`CREATE USER [<app-name>] FROM EXTERNAL PROVIDER;` plus `db_datareader`/`db_datawriter`, and `db_ddladmin`
if `Database:MigrateOnStartup` is `true`). For a user-assigned identity, also set `AZURE_CLIENT_ID`
(or use `Authentication=Active Directory Managed Identity;User Id=<client-id>`).

## API endpoints

Enums are serialized as strings (e.g. `"Confirmed"`, `"Suite"`).

| Method | Path | Description |
|---|---|---|
| GET | `/api/rooms?availableOnly=true` | List rooms (optionally only rooms free today) |
| GET | `/api/rooms/{id}` | Room details including `isAvailableToday` |
| GET | `/api/guests` | List guests |
| GET | `/api/guests/{id}` | Guest details |
| POST | `/api/guests` | Create a guest: `firstName`, `lastName`, `email`, `phone`, `address?`, `nationality?` |
| GET | `/api/reservations?status=CheckedIn` | List reservations (optional status filter: `Pending`, `Confirmed`, `CheckedIn`, `CheckedOut`, `Cancelled`, `NoShow`) |
| GET | `/api/reservations/{id}` | Reservation details |
| POST | `/api/reservations` | Create a reservation: `guestId`, `roomId`, `checkInDate`, `checkOutDate`, `adults`, `children`, `specialRequests?` |
| PATCH | `/api/reservations/{id}/checkin` | Check in a confirmed or pending reservation |
| PATCH | `/api/reservations/{id}/checkout` | Check out a checked-in reservation |
| PATCH | `/api/reservations/{id}/cancel` | Cancel a reservation that is not checked in or out |
| GET | `/api/summary` | Dashboard KPIs: occupancy, arrivals and departures today, revenue this month |
| GET | `/health` | Liveness check (no dependencies), API and Web |
| GET | `/health/ready` | Readiness check (database connectivity through `HotelDbContext`), API only |
| GET | `/swagger` | OpenAPI UI and `/swagger/v1/swagger.json` (**Development only**) |

[`src/ModernHotel.API/ModernHotel.API.http`](src/ModernHotel.API/ModernHotel.API.http) contains ready-to-run sample requests.

## Using it as the Foundry agent's tool

In [docs/14-ai-agent-foundry.md](../../docs/14-ai-agent-foundry.md), the agent is given an OpenAPI tool
for this API. Export the OpenAPI document from a Development instance (`/swagger/v1/swagger.json`) or
describe the endpoints above manually. Deploy the API with `ASPNETCORE_ENVIRONMENT=Production` and
restrict who can reach it, for example with App Service authentication or an API Management front door.

## What changed from the original source

- Removed the hard-coded `sa` password fallback. The connection string now comes only from configuration.
- CORS now uses a named policy built from `Cors:AllowedOrigins` instead of `AllowAnyOrigin`.
- Swagger is only served in Development.
- Startup migration is configurable, and failures are logged and rethrown instead of being swallowed.
- Added `/health` and `/health/ready` endpoints.
- Added optional Azure Monitor OpenTelemetry export.
- The Web app reads `HotelApi:BaseUrl`.
- Front-end libraries (Bootstrap 5.3.3, jQuery 3.7.1, jquery-validation 1.21.0, jquery-validation-unobtrusive 4.0.0) now load from the jsDelivr CDN instead of a vendored `wwwroot/lib` folder.
- Dockerfiles now run as a non-root user.
