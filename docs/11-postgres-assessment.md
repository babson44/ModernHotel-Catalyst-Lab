# 11 – PostgreSQL assessment & migration (Preview)

<!-- journey:header -->
<sub>🗺️ [Journey](START-HERE.md) › [1 Prepare](00-prereqs.md) › [2 Deploy](01-deploy.md) › [3 Discover](02-discover-appliance.md) › [4 Assess](04-assess-business-case.md) › [5 Plan waves](05-wave-planning.md) › **6 Migrate** › [7 Code and AI](13-code-insights-modernize-cli.md)</sub>

| Stage | Needed for | Who | ⏳ Meanwhile you can |
|---|---|---|---|
| **6 Migrate** | 🟢 Deep dive for **Wave 1** · path B | 👤 You + Catalyst | – |
<!-- /journey:header -->

> **Goal:** assess `hotel-pg` (PostgreSQL 14) with Catalyst's **PostgreSQL assessment (preview)**, deploy **Azure Database for PostgreSQL flexible server**, and move the `loyalty` database.
> **Time:** 30–45 min.
> **Product:** Azure Catalyst (formerly Azure Migrate).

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

**A1. Check that PostgreSQL was discovered.** In the left menu, select **Discover → Databases**. You should see the PostgreSQL 14 instance on hotel-pg.
- Not there? Discovery needs the **`pgauth`** credential (user `catalyst_discovery`) on the appliance. Linux SSH credentials alone aren't enough. See [02 §E](02-discover-appliance.md#e-add-guest-credentials-software-inventory-sql-web-apps-dependencies) and [99](99-troubleshooting.md#postgresql-not-discovered-by-the-appliance).

**A2. Already assessed it in [04](04-assess-business-case.md)?** The PostgreSQL workload is inside `asmtgrandazurehotel`. Open **Plan → Assessments** → `asmtgrandazurehotel` → the PostgreSQL entry, and go to **A5**.

**A3. To assess PostgreSQL on its own:** **Plan → Assessments** → **Create assessment** → name `asmtloyaltypg` → **Add workloads** → expand hotel-pg → tick the **PostgreSQL** instance → **Add** → **Next**.

**A4. General tab:**
- target location = lab region
- environment Production
- sizing **As on-premises**: PostgreSQL sizing is configuration-based in the preview

On the **Advanced** tab, select **Edit defaults** → **PostgreSQL**:
- Service tier: **General Purpose**, or **Burstable** for dev/test
- Storage: Premium SSD

Then **Review + create** → **Create**.

**A5. Review:**
- readiness
- recommended compute tier/SKU and storage
- version compatibility (14 → 14/16)
- unsupported extensions, if any
- monthly cost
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

- [Assess PostgreSQL workloads (preview)](https://learn.microsoft.com/azure/migrate/tutorial-assess-postgresql?view=migrate) · [PostgreSQL least-privilege account](https://learn.microsoft.com/azure/migrate/postgresql-least-privilege-configuration?view=migrate)
- [Migration service in Azure Database for PostgreSQL](https://learn.microsoft.com/azure/postgresql/migrate/migration-service/overview-migration-service-postgresql)
- [Microsoft Entra authentication for PostgreSQL flexible server](https://learn.microsoft.com/azure/postgresql/flexible-server/concepts-azure-ad-authentication)

<!-- journey:footer -->

---

**✅ Done when:** the `loyalty` database is restored on the flexible server and the loyalty app uses it.

| Previous | | Next |
|:---|:---:|---:|
| ↩️ [Back to Wave 1](05b-execute-waves.md#wave-1) | 🗺️ [Journey](START-HERE.md) | [12 – Files → Azure Files (Wave 0)](12-files-to-azure-files.md) ➡️ |
<!-- /journey:footer -->
