# 06b – Agent-based migration of a "physical" server

> **Goal:** demonstrate **agent-based** migration (replication appliance + Mobility service) using `hotel-legacy-phys`, the legacy reporting server.
> **Time:** 60–90 min hands-on + replication time.
> **Product:** Azure Catalyst (formerly Azure Migrate).

| ← Prev | [06 – Lift & shift](06-lift-and-shift.md) | Next → | [07 – SQL → SQL MI](07-sql-to-sqlmi.md) |
|---|---|---|---|

> ⚠️ **Honesty note.** `hotel-legacy-phys` is an **Azure VM pretending to be a physical server**. Catalyst's documented agent-based scope is **on-premises physical servers and other clouds (AWS, GCP, …)** – migrating an Azure VM this way is a **lab simulation** only. Recommended demo endings:
> 1. Stop at **"replication healthy + test migration"**, or
> 2. Replicate to a **different region / subscription landing zone** so you are not migrating "into itself".
> Never present this as a supported Azure-to-Azure method (use Azure Site Recovery / Azure Resource Mover for that).

## Feature status

| Capability | Status |
|---|---|
| Agent-based migration (physical/other clouds), modernized replication appliance | GA |
| Migrating an Azure VM as "physical" | **Not a supported scenario – simulation** |

## Lab values

| Item | Value |
|---|---|
| Source server | `hotel-legacy-phys` (`HOTEL-PHYS01`), WS2016, **10.10.2.4**, `snet-physical`; legacy web in `Xml` reporting mode |
| Deployed when | `deployPhysicalServer=true` (default) |
| Replication appliance | `targets/replication-appliance.bicep` → `snet-replication` (10.10.3.0/24) |
| Appliance spec (Learn, modernized) | WS2022 Desktop Experience, 8 vCPU, 16–32 GB RAM, 80 GB OS + **620 GB** data disk, ports **443 / 9443**, static IP/FQDN |

> Do **not** co-locate the replication appliance with the discovery appliance.

## Steps

### A. Deploy the replication appliance VM

```bash
az deployment group create -g <rg> \
  -f targets/replication-appliance.bicep \
  -p namePrefix=<prefix> adminPassword='<lab password>'
```

See [targets/README.md](../targets/README.md) for the exact parameter list. Needs ~8 vCPU of DSv5 quota.

### B. Get installer + key (portal)

1. Catalyst project → **Migrate / Execute → Servers** → **Discover** → *Are your machines virtualized?* **Not virtualized / Other** (physical, AWS, GCP…) – verify label.
2. Target region → **Create resources**.
3. *Install a new replication appliance* → **Download** the installer and the **registration key** (valid 5 days – verify).

### C. Install the replication appliance

1. Bastion RDP to the appliance VM (`labadmin`).
2. Copy installer + key, run the installer (accept defaults), paste/browse the key, sign in when prompted.
3. Wait until **Azure Site Recovery replication appliance** shows *healthy* in the portal (≈ 30 min).

### D. Install the Mobility service on hotel-legacy-phys

1. Bastion RDP to `hotel-legacy-phys` (`labadmin`).
2. Get the Mobility service installer for Windows from the appliance (installer folder per Learn *Install the Mobility service* – verify path for the modernized appliance) and the **configuration file** generated on the appliance.
3. Install and register (example, verify switches on Learn):
   ```powershell
   .\UnifiedAgentInstaller.exe /Platform vmware /Silent /Role MS /CSType CSPrime /InstallLocation "C:\Program Files (x86)\Microsoft Azure Site Recovery"
   & "C:\Program Files (x86)\Microsoft Azure Site Recovery\agent\UnifiedAgentConfigurator.exe" /SourceConfigFilePath "C:\Temp\config.json" /CSType CSPrime
   ```
   (`/Platform vmware` is used for physical servers too.)
4. Allow outbound 443/9443 from 10.10.2.4 → appliance (same VNet – NSGs permit by default).

### E. Replicate & test

1. **Replicate** → source *Physical or other* → appliance = your replication appliance → select `hotel-legacy-phys`.
2. Target: preferably a **different region/subscription** landing zone; otherwise `vnet-lz-<prefix>` / `snet-migrated-vms`. Security type Trusted Launch or Standard.
3. Wait for *Protected* → **Test migration** into `snet-test-migration` → check `http://<test-ip>/health` → `OK (Xml)`.
4. **Clean up test migration**. Stop here (recommended) or **Migrate**.

📸 *Screenshot placeholder: replicating machine hotel-legacy-phys – Health: Healthy, status Protected.*

## Expected result

Healthy agent-based replication and a successful test migration, showing the same Catalyst workflow customers use for physical/AWS/GCP servers.

## Cleanup / cost

- Disable replication, delete the replication appliance VM + its 620 GB disk, delete test/migrated VMs.
- Optionally redeploy the lab with `deployPhysicalServer=false` to save the B2ms cost.

## Learn

- [Migrate physical / other-cloud servers (agent-based)](https://learn.microsoft.com/azure/migrate/tutorial-migrate-physical-virtual-machines)
- [Replication appliance requirements](https://learn.microsoft.com/azure/migrate/migrate-replication-appliance)
- [Agent-based migration architecture](https://learn.microsoft.com/azure/migrate/agent-based-migration-architecture)
