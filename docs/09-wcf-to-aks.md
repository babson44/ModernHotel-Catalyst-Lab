# 09 – WCF service → AKS (CoreWCF or ASP.NET Core Web API)

<!-- journey:header -->
<sub>🗺️ [Journey](START-HERE.md) › [1 Prepare](00-prereqs.md) › [2 Deploy](01-deploy.md) › [3 Discover](02-discover-appliance.md) › [4 Assess](04-assess-business-case.md) › [5 Plan waves](05-wave-planning.md) › **6 Migrate** › [7 Code and AI](13-code-insights-modernize-cli.md)</sub>

| Stage | Needed for | Who | ⏳ Meanwhile you can |
|---|---|---|---|
| **6 Migrate** | 🟢 Deep dive for **Wave 2** · paths B, C (the code part needs no lab) | 👤 You + GitHub Copilot | AKS takes ~10 min to create: start the Copilot upgrade meanwhile |
<!-- /journey:header -->

> **Goal:** modernize `HotelLegacy.Services` (WCF on .NET Framework 4.8, IIS) with GitHub Copilot, containerize it, and run it on **AKS** with images in **ACR**.
> **Time:** 60–90 min (+ ~10 min AKS deployment).
> **Product:** Azure Catalyst (formerly Azure Migrate) + GitHub Copilot modernization.

## Feature status

| Capability | Status |
|---|---|
| Catalyst web app assessment → AKS target | GA |
| GitHub Copilot modernization for .NET | GA |
| CoreWCF (open-source, Microsoft-supported packages) | GA (verify support policy) |
| AKS, ACR | GA |

## The legacy service

| Endpoint | Binding |
|---|---|
| `http://hotel-svc.modernhotel.lab/ReservationService.svc` | SOAP `basicHttpBinding` |
| `/ReservationService.svc/rest/*` | `webHttpBinding` JSON |
| `/ReservationService.svc/rest/health` | `{"status":"OK"}` |

Consumers: hotel-web (`RatesServiceUrl`). Data: `HotelDb` (SQL).

## Choose a path

| Path | When | Result |
|---|---|---|
| **CoreWCF** | SOAP clients you can't change | Same contract, .NET 10, Linux container |
| **ASP.NET Core Web API** | Clients can move to REST/JSON | Clean minimal API; same routes as `/rest/*` |

Both run on AKS. The lab reference app `app/modern` contains a Web API version.

## Steps

### A. Modernize with Copilot

1. Open `app/legacy-dotnet` in VS Code → branch `modernize/hotel-svc`.
2. Copilot modernization → **assess** `HotelLegacy.Services` (target: AKS / containers).
3. Prompt (pick one):
   ```text
   Migrate HotelLegacy.Services from WCF on .NET Framework 4.8 to CoreWCF on .NET 10, keeping the
   ReservationService contract and basicHttpBinding, plus REST endpoints under /rest. Follow
   .github/modernize/rulebook/agent-rulebook.md and the hotel-managed-identity and hotel-observability skills.
   ```
   ```text
   Convert HotelLegacy.Services to an ASP.NET Core Web API on .NET 10 exposing the same /rest routes
   and /rest/health, with OpenAPI (Swagger) enabled.
   ```
4. Build and run locally; check `/rest/health`.

### B. Containerize

Ask Copilot *"Add a Dockerfile for a Linux .NET 10 container listening on 8080"* or use:

```dockerfile
FROM mcr.microsoft.com/dotnet/sdk:10.0 AS build
WORKDIR /src
COPY . .
RUN dotnet publish -c Release -o /out
FROM mcr.microsoft.com/dotnet/aspnet:10.0
WORKDIR /app
COPY --from=build /out .
ENV ASPNETCORE_HTTP_PORTS=8080
EXPOSE 8080
ENTRYPOINT ["dotnet", "HotelServices.dll"]   # adjust to your assembly name
```

### C. Deploy AKS + ACR

```bash
az deployment group create -g <rg> -f targets/aks.bicep -p namePrefix=<prefix>   # see targets/README.md
az acr build -r <acr-name> -t hotel-svc:1.0 .
az aks get-credentials -g <rg> -n <aks-name>
```

AKS uses `snet-aks` (10.20.8.0/22) in `vnet-lz-<prefix>`, so it can reach SQL MI ([07](07-sql-to-sqlmi.md)) privately.

### D. Run on AKS

```yaml
apiVersion: apps/v1
kind: Deployment
metadata: { name: hotel-svc }
spec:
  replicas: 2
  selector: { matchLabels: { app: hotel-svc } }
  template:
    metadata: { labels: { app: hotel-svc } }
    spec:
      containers:
        - name: hotel-svc
          image: <acr-name>.azurecr.io/hotel-svc:1.0
          ports: [{ containerPort: 8080 }]
          env:
            - name: ConnectionStrings__HotelDb
              valueFrom: { secretKeyRef: { name: hotel-db, key: conn } }
          readinessProbe: { httpGet: { path: /rest/health, port: 8080 } }
---
apiVersion: v1
kind: Service
metadata:
  name: hotel-svc
  annotations: { service.beta.kubernetes.io/azure-load-balancer-internal: "true" }
spec:
  type: LoadBalancer
  selector: { app: hotel-svc }
  ports: [{ port: 80, targetPort: 8080 }]
```

```bash
kubectl create secret generic hotel-db --from-literal=conn='<SQL MI connection string>'
kubectl apply -f hotel-svc.yaml
kubectl get svc hotel-svc   # internal IP in snet-aks
```

Better: replace the secret with **workload identity** + Entra auth to SQL MI (hotel-managed-identity skill).

### E. Repoint the web tier

Set `RatesServiceUrl` (legacy web) or the modern web's service URL to `http://<internal-lb-ip>/...`. From the host: `Invoke-RestMethod http://<internal-lb-ip>/rest/health`.

📸 *Screenshot placeholder: `kubectl get pods` 2/2 Running and health JSON.*

## Shortcut (no code changes)

Skip the CoreWCF port: deploy the ready-made REST API `ModernHotel.API` (.NET 10, from `app/modern`) to AKS with one command. It replaces the WCF `hotel-svc` and keeps its data in SQL Managed Instance, passwordless.

**Before you start**

- Wave 2 targets exist: `./scripts/Deploy-WaveTargets.ps1 -ResourceGroup <rg> -Wave 2` (or `targets/acr.bicep`, `targets/aks.bicep`, `targets/sqlmi.bicep`). SQL MI must be **Ready** (first creation takes hours).
- You are the SQL MI **Entra admin** (Wave 2 sets the signed-in user) and **Owner** (or User Access Administrator) on the resource group, so the script can grant roles.
- Azure CLI signed in (`az login`). No Docker, kubectl or network path to the cluster needed: the image is built with `az acr build` and Kubernetes is driven with `az aks command invoke`.

```powershell
.\scripts\Deploy-ModernApps.ps1 -ResourceGroup <rg> -App api
```

What the script does (safe to re-run):

1. Grants the roles it needs: AcrPull for the cluster, Network Contributor on `snet-aks` (internal load balancer) and AKS RBAC Cluster Admin for you.
2. Creates the managed identity `id-<prefix>-hotel-api` and federates it with the Kubernetes service account `hotel/hotel-api` (**workload identity** – no secret in the cluster).
3. Creates the database **`ModernHotelDb`** on SQL MI and an Entra user for the identity. If [go-sqlcmd](https://learn.microsoft.com/sql/tools/sqlcmd/go-sqlcmd-utility) is installed and SQL MI is reachable, the script runs this for you. Otherwise it prints the T-SQL; run it as the Entra admin (SSMS or sqlcmd from the lab host, connected to `master`):

   ```sql
   IF DB_ID(N'ModernHotelDb') IS NULL CREATE DATABASE [ModernHotelDb];
   GO
   USE [ModernHotelDb];
   CREATE USER [id-<prefix>-hotel-api] FROM EXTERNAL PROVIDER;
   ALTER ROLE db_datareader ADD MEMBER [id-<prefix>-hotel-api];
   ALTER ROLE db_datawriter ADD MEMBER [id-<prefix>-hotel-api];
   ALTER ROLE db_ddladmin  ADD MEMBER [id-<prefix>-hotel-api];
   ```

4. Builds the image `modern-hotel-api` in ACR and applies [app/modern/k8s/hotel-api.yaml](../app/modern/k8s/hotel-api.yaml): 2 replicas, `Authentication=Active Directory Default`, health probes, and an **internal** load balancer in `snet-aks`.
5. Prints the API address, for example `http://10.x.x.x/`. The web shortcut in [08](08-dotnet-to-appservice-copilot.md#shortcut-no-code-changes) uses it automatically.

> **Why a new database and not the migrated `HotelDb`?** The modern API uses EF Core and creates its own schema at start-up (`Database__MigrateOnStartup=true`). That schema differs from the legacy tables (for example `RoomType`/`RoomRates` vs `Type`, `datetime` vs `datetime2`, no `__EFMigrationsHistory`). Pointing it at `HotelDb` could fail or change the data you just migrated in [07](07-sql-to-sqlmi.md), so the shortcut uses `ModernHotelDb` and leaves `HotelDb` untouched. The API's EF Core migration seeds sample data into the new database on first start. Moving real data into the new schema is part of the full modernization. Use `-SqlDatabaseName` to choose another name.

Test from the lab host (it is peered with the AKS VNet):

```powershell
Invoke-RestMethod http://<internal-lb-ip>/health
Invoke-RestMethod http://<internal-lb-ip>/api/rooms
```

If the pods keep restarting, the database user above is usually missing or SQL MI is not Ready yet: run the T-SQL and the pods recover on their own (re-running the script is also safe). If `CREATE USER` cannot find the identity, give the SQL MI's identity the **Directory Readers** role ([07](07-sql-to-sqlmi.md)).

**What it proves:** a containerized .NET 10 service on AKS reaches SQL MI privately with no password, using workload identity.

**What it skips:** the WCF → CoreWCF/REST port with Copilot (steps A–D). The WCF contract itself is gone; the modern web app calls the REST endpoints instead.

## Cleanup / cost

`az aks delete -g <rg> -n <aks-name> --yes --no-wait` and delete the ACR.

## Learn

- [GitHub Copilot modernization for .NET](https://learn.microsoft.com/dotnet/azure/migration/appmod/overview)
- [CoreWCF](https://github.com/CoreWCF/CoreWCF) · [Migrate WCF to CoreWCF](https://learn.microsoft.com/dotnet/core/porting/upgrade-assistant-wcf) (verify)
- [AKS quickstart](https://learn.microsoft.com/azure/aks/learn/quick-kubernetes-deploy-cli) · [ACR build](https://learn.microsoft.com/azure/container-registry/container-registry-quickstart-task-cli)

<!-- journey:footer -->

---

**✅ Done when:** the hotel API runs on AKS behind the internal load balancer.

| Previous | | Next |
|:---|:---:|---:|
| ↩️ [Back to Wave 2](05b-execute-waves.md#wave-2) | 🗺️ [Journey](START-HERE.md) | [10 – Java → Container Apps (Wave 1)](10-java-to-aca.md) ➡️ |
<!-- /journey:footer -->
