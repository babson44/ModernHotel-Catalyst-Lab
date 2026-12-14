# Optional migration targets

The lab template (`infra/main.bicep`) deliberately does **not** create expensive migration targets.
Deploy these into the **same resource group** when you reach the matching guide. Every module looks up the
existing `vnet-lz-<prefix>` / `log-<prefix>` resources by `namePrefix` (default `mhcat`).

| File | Creates | Used in | Rough cost (estimate) |
|---|---|---|---|
| `acr.bicep` | Container registry (Basic) | 09, 10 | ~$5/mo |
| `aks.bicep` | AKS (Free tier, 2× D4s_v5 Azure Linux, overlay CNI, Entra RBAC, workload identity) in `snet-aks` | 09 | ~$280/mo |
| `aca.bicep` | Container Apps environment (workload profiles) in `snet-aca` + user-assigned identity | 10 | consumption |
| `appservice.bicep` | App Service plan (P0v3 **or** Managed Instance P1v4) + web app + App Insights | 08 | ~$75–$300/mo |
| `sqlmi.bicep` | SQL Managed Instance GP Gen5 4 vCore, **Entra-only auth**, in `snet-sqlmi` | 07 | ~$750/mo (first deploy 30–60+ min) |
| `postgres-flex.bicep` | PostgreSQL flexible server B1ms + private endpoint + private DNS | 11 | ~$15/mo |
| `storage-files.bicep` | Storage account + `hoteldocs` share + Storage Mover + project (mover falls back to **eastus2** if your region lacks Storage Mover; override with `storageMoverLocation`) | 12 | ~$10/mo |
| `migration-vault.bicep` | Public, RBAC-only Key Vault for migration credentials (SMB, PostgreSQL admin). The lab Key Vault is private, so Catalyst/Storage Mover can't read it | 05b, 11, 12 | ~$0 |
| `sql-migration.bicep` | Backup storage account + `hoteldb-backups` container + Database Migration Service (SQL MI offline migration) | 07 | ~$0 + storage |
| `replication-appliance.bicep` | WS2022 VM (8 vCPU, 620 GB cache disk) in on-prem `snet-replication` | 06b | ~$280/mo 24x7 |

> Costs are indicative pay-as-you-go estimates for US regions. Delete targets as soon as you finish a module.

## One command per wave (recommended)

`scripts/Deploy-WaveTargets.ps1` deploys exactly the targets a wave needs, sets the roles Catalyst wave execution needs, and prints the values for **Configure parameters**. It shows the cost and asks before creating anything.

```powershell
./scripts/Deploy-WaveTargets.ps1 -Wave 0 -ResourceGroup <rg>    # Azure Files + Storage Mover + agent VM + migration vault
./scripts/Deploy-WaveTargets.ps1 -Wave 1 -ResourceGroup <rg>    # ACR + Container Apps + PostgreSQL flexible server
./scripts/Deploy-WaveTargets.ps1 -Wave 2 -ResourceGroup <rg>    # SQL MI + DMS + backup storage + AKS + App Service
./scripts/Deploy-WaveTargets.ps1 -Wave 3 -ResourceGroup <rg>    # Replication appliance (agent-based rehost)
./scripts/Deploy-WaveTargets.ps1 -Wave 2 -ResourceGroup <rg> -Remove   # tear a wave down (-Wave All removes everything)
```

See [docs/05b-execute-waves.md](../docs/05b-execute-waves.md).

## Commands (one module at a time)

```bash
RG=rg-mhcat-lab          # your lab resource group
ME=$(az ad signed-in-user show --query id -o tsv)
UPN=$(az ad signed-in-user show --query userPrincipalName -o tsv)
KV=$(az keyvault list -g $RG --query "[0].name" -o tsv)

# Container registry (shared by AKS + ACA)
ACR=$(az deployment group create -g $RG -f targets/acr.bicep --query properties.outputs.acrName.value -o tsv)

# AKS for the modernized reservation service
az deployment group create -g $RG -f targets/aks.bicep -p acrName=$ACR

# Container Apps environment for the upgraded loyalty service
az deployment group create -g $RG -f targets/aca.bicep -p acrName=$ACR

# App Service (standard) or Managed Instance on App Service
az deployment group create -g $RG -f targets/appservice.bicep -p planMode=Standard netFrameworkVersion=v8.0
az deployment group create -g $RG -f targets/appservice.bicep -p planMode=ManagedInstance

# SQL Managed Instance (Entra-only admin = you)
az deployment group create -g $RG -f targets/sqlmi.bicep -p entraAdminLogin=$UPN entraAdminObjectId=$ME

# PostgreSQL flexible server (Entra-only by default)
az deployment group create -g $RG -f targets/postgres-flex.bicep -p entraAdminName=$UPN entraAdminObjectId=$ME

# Azure Files + Storage Mover
az deployment group create -g $RG -f targets/storage-files.bicep

# Replication appliance for the agent-based (physical) scenario
az deployment group create -g $RG -f targets/replication-appliance.bicep \
  -p adminPassword="$(az keyvault secret show --vault-name $KV -n lab-admin-password --query value -o tsv)"
```

PowerShell users: replace `$(...)` with `$( ... )` equivalents or set variables first, e.g.
`$ME = az ad signed-in-user show --query id -o tsv`.

## Notes
- **SQL MI** never gets a SQL admin login/password from this template. Create contained users from Entra identities
  (`CREATE USER [app-identity] FROM EXTERNAL PROVIDER`). DMS/Catalyst SQL migration to SQL MI needs SQL MI admin rights;
  sign in with the Entra admin.
- **App Service Managed Instance** is generally available only in select regions and Pv4/Pmv4 SKUs (Microsoft Learn, 2026).
  If the deployment fails with a region/SKU error, use `planMode=Standard`.
- **AKS Windows node pool** (only for containerizing the *unchanged* .NET Framework WCF service):
  `az aks nodepool add -g $RG --cluster-name aks-mhcat -n win22 --os-type Windows --os-sku Windows2022 --node-count 1`.
- **Clean up**: `az resource delete --ids <id>` or delete the whole lab resource group when you are done.
