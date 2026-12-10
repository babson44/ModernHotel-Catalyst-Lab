# 01 – Deploy the lab

> New to the lab? Read [01b - What happens step by step](01b-what-happens-step-by-step.md) for a plain-English walkthrough of every resource and bootstrap step.

> **Goal:** deploy the Grand Azure Hotel "on-premises" estate (nested Hyper-V host + 6 guests + Catalyst appliance) and the empty landing zone.
> **Time:** ~10 min of clicks, then **2–3 h** of unattended bootstrap (media downloads include the ~7.5 GB appliance VHD).
> **Product:** Azure Catalyst (formerly Azure Migrate).

| ← Prev | [00 – Prerequisites](00-prereqs.md) | Next → | [02 – Discover with the appliance](02-discover-appliance.md) |
|---|---|---|---|

## Option A – Deploy to Azure button

1. Open the repo [README](../README.md) and select **Deploy to Azure**.
2. Choose subscription, **new** resource group (e.g. `rg-mhcat-lab`), region (see [00 §2](00-prereqs.md#2-region)).
3. Enter `adminPassword` (keep it – it is also every guest's `labadmin` password). Leave the rest at defaults unless noted below.
4. **Review + create**. ARM finishes in ~15–25 min; the host bootstrap continues afterwards.

## Option B – `azd up`

```bash
git clone https://github.com/babson44/ModernHotel-Catalyst-Lab.git
cd ModernHotel-Catalyst-Lab
azd auth login
azd env new mhcat-lab                 # resource group = rg-mhcat-lab
azd env set AZURE_LOCATION centralus
azd up                                # prompts for adminPassword
```

Optional: `azd env set userPrincipalId $(az ad signed-in-user show --query id -o tsv)` to grant yourself **Key Vault Secrets User**.

## Parameters (`infra/main.bicep`)

| Parameter | Default | Notes |
|---|---|---|
| `location` | RG location | Catalyst geography + Esv5 capacity |
| `namePrefix` | `mhcat` | Used in every resource name (`<prefix>` below) |
| `adminUsername` | `labadmin` | Host, physical VM and all guests |
| `adminPassword` | – (secure) | Stored in Key Vault as `lab-admin-password` |
| `hostVmSize` | `Standard_E16s_v5` | 16 vCPU / 128 GB; must support nested virtualization |
| `hostDataDiskSizeGB` | `1024` | Becomes `F:` (VHDs, media) |
| `autoShutdownEnabled` / `autoShutdownTime` / `autoShutdownTimeZone` | `true` / `1900` / `UTC` | Host + physical VM |
| `deployBastion` | `true` | `bas-<prefix>` Standard, native client enabled |
| `deployPhysicalServer` | `true` | `hotel-legacy-phys` for [06b](06b-agent-based-physical.md) |
| `physicalServerVmSize` | `Standard_B2ms` | |
| `deployRecoveryVault` | `true` | `rsv-<prefix>` |
| `peerLandingZone` | `true` | Peers `vnet-onprem-<prefix>` ↔ `vnet-lz-<prefix>` |
| `appReleaseTag` | `v0.1.3` | GitHub release the guests download legacy apps from |
| `_artifactsLocation` / `_artifactsLocationSasToken` | repo raw URL / empty | Only change when testing a fork |
| `userPrincipalId` | empty | Optional KV Secrets User grant |

## What gets deployed

| Resource | Name |
|---|---|
| On-prem VNet | `vnet-onprem-<prefix>` 10.10.0.0/16 (`snet-hyperv-host`, `snet-physical`, `snet-replication`, `AzureBastionSubnet`) |
| Landing-zone VNet | `vnet-lz-<prefix>` 10.20.0.0/16 (`snet-migrated-vms`, `snet-test-migration`, `snet-appsvc-integration`, `snet-aca`, `snet-aks`, `snet-sqlmi`, `snet-private-endpoints`) |
| Hyper-V host | `vm-<prefix>-hv` (`HV-HOST01`, 10.10.1.4, no public IP, Security type Standard) |
| Physical server | `hotel-legacy-phys` (`HOTEL-PHYS01`, 10.10.2.4) |
| Bastion / NAT GW | `bas-<prefix>` / `ng-<prefix>` |
| Key Vault | `kv-<prefix>-<uniq>` |
| Log Analytics | `log-<prefix>` |
| Catalyst project | `migr-<prefix>` (you may also create a fresh one in the portal) |
| Recovery Services vault | `rsv-<prefix>` |

## What the host bootstrap does

`scripts/host/Initialize-LabHost.ps1` runs via Custom Script Extension and re-registers itself as SYSTEM task `ModernHotelLabBootstrap` so it survives reboots. State: `C:\Lab\state.json`.

| # | Phase | What happens | Typical time |
|---|---|---|---|
| 1 | `Disk` | Initialise data disk → `F:` | 1 min |
| 2 | `HyperV` | Install Hyper-V role + **reboot** | 5–10 min |
| 3 | `Network` | Internal switch + WinNAT `LabNAT` 192.168.10.0/24, DNS zone `modernhotel.lab`, DHCP | 3 min |
| 4 | `Secrets` | Generate `hotel-sql-app-password`, `loyalty-pg-app-password` → Key Vault | 1 min |
| 5 | `Media` | Download WS2016/Ubuntu media, appliance VHD (~7.5 GB), release assets | 30–60 min |
| 6 | `GuestDisks` | Build Gen2 VHDXs from images | 15–25 min |
| 7 | `GuestVMs` | Create VMs (Secure Boot **off**), attach cloud-init seed ISOs | 5 min |
| 8 | `WaitGuests` | Wait for heartbeat / SSH, base config (static IP, WinRM, RDP, SAN policy, sshd) | 15–30 min |
| 9 | `Workloads` | Install role workloads from Release assets (SQL 2016, IIS + MVC 5, WCF, Tomcat 9, PostgreSQL 14, SMB) | 30–60 min |
| 10 | `SmokeTest` | HTTP/SQL/SMB checks | 2 min |
| 11 | `Appliance` | Import + start Catalyst appliance (192.168.10.20) – **not registered** | 10 min |
| 12 | `Tools` | Replication provider, Collector, appliance script, `gh` → `C:\Lab\tools` | 10 min |
| 13 | `Finalize` | Write `C:\Lab\LAB-STATUS.md` + desktop shortcut | 1 min |

## Watch progress

1. Portal → `vm-<prefix>-hv` → **Connect → Bastion** → user `labadmin`, your deployment password.
   CLI alternative: `az network bastion rdp -n bas-<prefix> -g <rg> --target-resource-id $(az vm show -g <rg> -n vm-<prefix>-hv --query id -o tsv)`
2. Open **`C:\Lab\LAB-STATUS.md`** (desktop shortcut) – current phase and results.
3. Logs: `C:\Lab\logs\<phase>.log` (e.g. `Media.log`).
4. Run `Get-LabStatus.ps1` (lab scripts folder, see LAB-STATUS.md) in an elevated PowerShell – VM state, heartbeat, IP and HTTP checks.

Retrieve the password any time:

```bash
az keyvault secret show --vault-name kv-<prefix>-<uniq> -n lab-admin-password --query value -o tsv
```

### Expected result

📸 *Screenshot placeholder: LAB-STATUS.md showing all phases ✅ and a guest table – hotel-web .11, hotel-svc .12, hotel-sql .13, hotel-java .14, hotel-pg .15, hotel-files .16, azmigrate-appliance .20 – all Running with heartbeat OK.*

Quick checks from the host:

| URL / command | Expect |
|---|---|
| `http://hotel-web.modernhotel.lab/health` | `OK` |
| `http://hotel-svc.modernhotel.lab/ReservationService.svc/rest/health` | `"status":"OK"` |
| `http://hotel-java.modernhotel.lab:8080/loyalty/actuator/health` | `{"status":"UP"}` |
| `Test-NetConnection hotel-sql.modernhotel.lab -Port 1433` | True |
| `dir \\hotel-files\HotelDocs` | Sample documents |

## Start / stop & cost

- Auto-shutdown stops the host (and physical VM) at **19:00 UTC**. Nested guests stop with it.
- Next day: start `vm-<prefix>-hv` in the portal, Bastion in, run **`Start-Lab.ps1`** (starts SQL/PG first, then services, web, files, appliance). Before a manual stop run **`Stop-Lab.ps1`**.
- Delete everything: `azd down --purge` or delete the resource group (also delete targets created in later docs).

## Feature status

| Item | Status |
|---|---|
| Nested virtualization on Esv5 (Standard security type) | GA |
| Azure Bastion Standard, native client | GA |

## Learn

- [Esv5 series (Nested virtualization: Supported)](https://learn.microsoft.com/azure/virtual-machines/ev5-esv5-series)
- [Azure Bastion native client](https://learn.microsoft.com/azure/bastion/connect-vm-native-client-windows)
- [Auto-shutdown for VMs](https://learn.microsoft.com/azure/virtual-machines/auto-shutdown-vm)
