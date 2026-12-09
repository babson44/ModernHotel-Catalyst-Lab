# 11 – PostgreSQL assessment & migration (Preview)

> **Goal:** assess `hotel-pg` (PostgreSQL 14) with Catalyst's **PostgreSQL assessment (preview)**, deploy **Azure Database for PostgreSQL flexible server**, and move the `loyalty` database.
> **Time:** 30–45 min.
> **Product:** Azure Catalyst (formerly Azure Migrate).

| ← Prev | [10 – Java → ACA](10-java-to-aca.md) | Next → | [12 – Files → Azure Files](12-files-to-azure-files.md) |
|---|---|---|---|

## Feature status

| Capability | Status |
|---|---|
| PostgreSQL discovery + assessment in Catalyst | **Preview** (Learn: *Tutorial: Assess PostgreSQL workloads for migration using Azure Catalyst (preview)*) |
| Migration service in Azure Database for PostgreSQL | GA (verify for your source type) |
| pg_dump / pg_restore | Native tooling |

## Lab values

| Item | Value |
|---|---|
| Source | `hotel-pg` 192.168.10.15, Ubuntu 22.04, PostgreSQL 14, DB `loyalty`, role `loyalty_app` (password in Key Vault `loyalty-pg-app-password`) |
| Target | `targets/postgres-flex.bicep` in `vnet-lz-<prefix>` |
| Consumer | loyalty app ([10](10-java-to-aca.md)) |

## Steps

### A. Assess (preview)

1. Ensure the appliance discovered PostgreSQL on hotel-pg ([02 §E](02-discover-appliance.md#e-add-guest-credentials-software-inventory-sql-web-apps-dependencies)) – needs Linux credentials and, if requested, PostgreSQL credentials.
2. Project → **Assess → PostgreSQL** (verify label) → select hotel-pg instance → target **Azure Database for PostgreSQL flexible server**.
3. Review: recommended compute tier/SKU, storage, version compatibility (14 → 14/16), extensions, monthly cost.

📸 *Screenshot placeholder: PostgreSQL assessment with recommended SKU (e.g. Burstable B1ms / General Purpose D2ds) and readiness Ready.*

### B. Deploy the target

```bash
az deployment group create -g <rg> -f targets/postgres-flex.bicep \
  -p namePrefix=<prefix> administratorLoginPassword='<lab password>'   # see targets/README.md
```

### C. Migrate the data

The nested guest sits behind WinNAT, so Azure services can't initiate connections to it. Pick one:

**Option 1 – pg_dump / pg_restore (simplest, outbound from the guest)**

```bash
# on hotel-pg (ssh labadmin@192.168.10.15 from the host)
sudo apt-get install -y postgresql-client
pg_dump -h localhost -U loyalty_app -d loyalty -Fc -f loyalty.dump
pg_restore -h <pg-name>.postgres.database.azure.com -U <admin> -d loyalty --no-owner -v loyalty.dump
```

Create database `loyalty` on the target first (`az postgres flexible-server db create`). Reaching the server: public access with a firewall rule for the NAT gateway IP, or private access via peering (DNS: link the private DNS zone or use the host's DNS forwarder).

**Option 2 – Migration service in Azure Database for PostgreSQL (portal)**

1. Requires the flexible server in **private access (VNet)** mode in `vnet-lz-<prefix>` so it can reach the host over peering. On the host, publish the guest and open the firewall: `Add-NetNatStaticMapping -NatName LabNAT -Protocol TCP -ExternalIPAddress 0.0.0.0 -ExternalPort 5432 -InternalIPAddress 192.168.10.15 -InternalPort 5432` and `New-NetFirewallRule -DisplayName PG-5432 -Direction Inbound -Protocol TCP -LocalPort 5432 -Action Allow`.
2. On hotel-pg allow `10.20.0.0/16` in `pg_hba.conf` and `listen_addresses='*'`; restart PostgreSQL.
3. Flexible server → **Migration** → *Create* → source **On-premises server**, host `10.10.1.4` (host IP), port 5432, offline mode, database `loyalty` → validate & migrate.
4. Remove the static mapping afterwards.

### D. Validate

```bash
psql "host=<pg-name>.postgres.database.azure.com dbname=loyalty user=<admin> sslmode=require" \
  -c "select count(*) from members;"   # table name per schema – expect 15
```

Then connect the loyalty app with managed identity ([10 §C](10-java-to-aca.md#c-target-database)).

## Cleanup / cost

`az postgres flexible-server delete -g <rg> -n <pg-name> --yes`.

## Learn

- *Tutorial: Assess PostgreSQL workloads for migration using Azure Catalyst (preview)* – [search Learn](https://learn.microsoft.com/search/?terms=Assess%20PostgreSQL%20workloads%20Azure%20Catalyst)
- [Migration service in Azure Database for PostgreSQL](https://learn.microsoft.com/azure/postgresql/migrate/migration-service/overview-migration-service-postgresql)
- [Microsoft Entra authentication for PostgreSQL flexible server](https://learn.microsoft.com/azure/postgresql/flexible-server/concepts-azure-ad-authentication)
