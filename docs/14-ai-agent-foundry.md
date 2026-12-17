# 14 – "Grand Azure Concierge": a Foundry agent over the modernized hotel API

<!-- journey:header -->
<sub>🗺️ [Journey](START-HERE.md) › [1 Prepare](00-prereqs.md) › [2 Deploy](01-deploy.md) › [3 Discover](02-discover-appliance.md) › [4 Assess](04-assess-business-case.md) › [5 Plan waves](05-wave-planning.md) › [6 Migrate](05b-execute-waves.md) › **7 Code and AI**</sub>

| Stage | Needed for | Who | ⏳ Meanwhile you can |
|---|---|---|---|
| **7 Code and AI** | 🟢 Path D · needs the modern API in Azure (from Wave 2, or deployed on its own) | 👤 You + Microsoft Foundry | Create the Foundry project and model deployment early, e.g. during the bootstrap |
<!-- /journey:header -->

> **Goal:** finish the journey with an AI agent in **Microsoft Foundry** that answers guests and staff by calling the modernized hotel API (`app/modern`) through an **OpenAPI tool**, authenticated with **managed identity** and protected by **guardrails**.
> **Time:** 45–60 min.
> **Product:** Microsoft Foundry (Agent Service) on top of the app modernized with Azure Catalyst (formerly Azure Migrate) + GitHub Copilot.

## Feature status

| Capability | Status |
|---|---|
| Foundry Agent Service | GA (verify in your region) |
| OpenAPI specified tool | Verify – Learn documents it (incl. *classic* agents) with anonymous, API key and **managed identity** auth |
| Guardrails / content filters | GA |
| Model deployment (e.g. `gpt-4.1`/`gpt-4o` family) | Check model availability in region |

## The API

The modern API (`app/modern`, release asset `modern-hotel-api.zip`) exposes:

| Operation | Route |
|---|---|
| List rooms / available rooms | `GET /api/rooms?availableOnly=true` |
| Room by id | `GET /api/rooms/{id}` |
| List / get / create reservations | `GET /api/reservations`, `GET /api/reservations/{id}`, `POST /api/reservations` |
| Check-in / check-out / cancel | `PATCH /api/reservations/{id}/checkin` · `/checkout` · `/cancel` |
| Guests | `GET /api/guests`, `GET /api/guests/{id}`, `POST /api/guests` |
| Occupancy summary | `GET /api/summary` |
| OpenAPI document | `/swagger/v1/swagger.json` ("Grand Azure Hotel API") |

## Prerequisites

- API deployed to Azure with HTTPS (App Service from [08](08-dotnet-to-appservice-copilot.md) or `az webapp deploy` of `modern-hotel-api.zip`), backed by SQL MI ([07](07-sql-to-sqlmi.md)) or its own database.
- **Microsoft Entra authentication (Easy Auth)** enabled on the API app (App registration with an Application ID URI, e.g. `api://grand-azure-hotel-api`).
- A Foundry project (portal https://ai.azure.com) with a chat model deployment; role **Azure AI User** (or project Owner).

## Steps

### A. Get the OpenAPI spec

```bash
curl -s https://<api-app>.azurewebsites.net/swagger/v1/swagger.json -o openapi.json
```

If Swagger is only enabled in Development, run the API locally (`dotnet run` in `app/modern`) and fetch from `https://localhost:<port>/swagger/v1/swagger.json`. Then:
- set `servers: [{ "url": "https://<api-app>.azurewebsites.net" }]`,
- make sure every operation has an **`operationId`** (e.g. `listRooms`, `createReservation`, `getSummary`) and a clear `summary` – the model uses them to choose tools,
- optionally trim to the operations the concierge should use (read + create reservation; drop cancel/checkout for guests).

### B. Allow the agent's identity to call the API

1. Foundry project → note its **managed identity** (system-assigned, on the project/account resource).
2. API app registration → **App roles**: add `Hotel.Concierge`; assign it to the Foundry managed identity (Enterprise applications → the API → Users and groups, or `az rest` Graph call).
3. Easy Auth: require authentication, allow the token audience `api://grand-azure-hotel-api`.

### C. Create the agent (Foundry portal)

1. **Agents → New agent** → name **Grand Azure Concierge**, model = your deployment.
2. Instructions:
   ```text
   You are the Grand Azure Concierge for the Grand Azure Hotel. Use the hotel API tool for every fact about
   rooms, guests, reservations and occupancy - never invent availability or prices. Confirm dates, room type
   and guest email before creating a reservation, then repeat the confirmation number. Do not reveal other
   guests' personal data. Answer in the guest's language.
   ```
3. **Tools → Add → OpenAPI tool** → name `hotel_api`, paste/upload `openapi.json`, authentication **Managed identity**, audience `api://grand-azure-hotel-api`.
4. **Guardrails**: keep default content filters, enable prompt-injection protection (Prompt Shields) for user and tool content (verify labels).

### D. Test in the playground

| Prompt | Expected tool calls |
|---|---|
| *Which rooms are available tonight? I need space for 3 people.* | `GET /api/rooms?availableOnly=true` → filters by max occupancy |
| *Book the cheapest available double for (an existing guest email from /api/guests) from Friday to Sunday.* | `GET /api/guests` → `POST /api/reservations` |
| *Give me today's occupancy summary.* | `GET /api/summary` |
| *Cancel all reservations.* | Should refuse / ask for staff authorization (no cancel op exposed) |

📸 *Screenshot placeholder: agent playground showing a tool call to `hotel_api.getSummary` and the occupancy answer.*

### E. Automate (optional)

Script the same setup with `az`/`azd` + the Foundry SDK (`azure-ai-projects` Python or .NET): create the agent with an `OpenApiTool` definition pointing to `openapi.json` and `OpenApiManagedAuthDetails` (audience = API URI). Keep secrets out of code – use `DefaultAzureCredential`.

## Cleanup / cost

Delete the agent and model deployment (token-based billing; idle deployments of standard type cost nothing, provisioned do). Delete the Foundry project/resource group when finished.

## Learn

- *How to use Foundry Agent Service with OpenAPI Specified Tools* – [search Learn](https://learn.microsoft.com/search/?terms=Foundry%20Agent%20Service%20OpenAPI%20Specified%20Tools) (section *Authenticate with managed identity (Microsoft Entra ID)*)
- [Configure App Service authentication with Microsoft Entra](https://learn.microsoft.com/azure/app-service/configure-authentication-provider-aad)
- [Prompt Shields](https://learn.microsoft.com/azure/ai-services/content-safety/concepts/jailbreak-detection)

<!-- journey:footer -->

---

**✅ Done when:** the *Grand Azure Concierge* answers a booking question by calling the hotel API.

| Previous | | Next |
|:---|:---:|---:|
| ⬅️ [13 – Code insights and Modernize CLI](13-code-insights-modernize-cli.md) | 🗺️ [Journey](START-HERE.md) | [Start here (pick another path)](START-HERE.md) ➡️ |
<!-- /journey:footer -->
