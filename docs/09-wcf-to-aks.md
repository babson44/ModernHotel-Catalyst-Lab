# 09 – WCF service → AKS (CoreWCF or ASP.NET Core Web API)

> **Goal:** modernize `HotelLegacy.Services` (WCF on .NET Framework 4.8, IIS) with GitHub Copilot, containerize it, and run it on **AKS** with images in **ACR**.
> **Time:** 60–90 min (+ ~10 min AKS deployment).
> **Product:** Azure Catalyst (formerly Azure Migrate) + GitHub Copilot modernization.

| ← Prev | [08 – .NET → App Service](08-dotnet-to-appservice-copilot.md) | Next → | [10 – Java → ACA](10-java-to-aca.md) |
|---|---|---|---|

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

## Cleanup / cost

`az aks delete -g <rg> -n <aks-name> --yes --no-wait` and delete the ACR.

## Learn

- [GitHub Copilot modernization for .NET](https://learn.microsoft.com/dotnet/azure/migration/appmod/overview)
- [CoreWCF](https://github.com/CoreWCF/CoreWCF) · [Migrate WCF to CoreWCF](https://learn.microsoft.com/dotnet/core/porting/upgrade-assistant-wcf) (verify)
- [AKS quickstart](https://learn.microsoft.com/azure/aks/learn/quick-kubernetes-deploy-cli) · [ACR build](https://learn.microsoft.com/azure/container-registry/container-registry-quickstart-task-cli)
