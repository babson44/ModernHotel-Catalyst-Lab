# 12 – SMB file share → Azure Files with Azure Storage Mover

> **Goal:** move `\\hotel-files\HotelDocs` to an **Azure file share** using **Azure Storage Mover**, with the agent running as a VM on the lab's Hyper-V host.
> **Time:** 45–60 min.
> **Product:** Azure Catalyst (formerly Azure Migrate) + Azure Storage Mover.

| ← Prev | [11 – PostgreSQL](11-postgres-assessment.md) | Next → | [13 – Code insights & Modernize CLI](13-code-insights-modernize-cli.md) |
|---|---|---|---|

## Feature status

| Capability | Status |
|---|---|
| Azure Files | GA |
| Azure Storage Mover, SMB source → Azure file share | GA – verify on Learn for your region |
| File-share migration started from Catalyst (wave 0) | Verify in portal |

## Lab values

| Item | Value |
|---|---|
| Source | `hotel-files` 192.168.10.16, WS2016, share **`\\hotel-files\HotelDocs`** (`C:\Shares\HotelDocs`) |
| Source credentials | `labadmin` / lab password (stored in Key Vault for Storage Mover) |
| Agent | Storage Mover agent VM on `HV-HOST01`, switch `LabNAT`, DHCP IP (.100–.199) |
| Target | `targets/storage-files.bicep` (storage account + file share) |

## Steps

### A. Deploy the target

```bash
az deployment group create -g <rg> -f targets/storage-files.bicep -p namePrefix=<prefix>   # see targets/README.md
```

### B. Create the Storage Mover resource

Portal → **Storage Mover** → Create → name `sm-<prefix>`, lab RG, same region.

### C. Deploy the agent on the Hyper-V host

1. Download the **Storage Mover agent VHD** from the Microsoft Download Center link on Learn (*Deploy an Azure Storage Mover agent*) to `F:\Lab\media` on the host.
2. Check the current **minimum vCPU / RAM / disk** and **VM generation** on that Learn page (resource needs scale with the *number of files*, not the data size) – the host has plenty of headroom.
3. Hyper-V Manager → **New VM** `sm-agent01` → use the downloaded VHD → network **LabNAT** → start.
4. Log on to the console with the default credentials documented on Learn and **change the password** immediately (verify the default).
5. The agent gets an IP from the host DHCP scope and reaches Azure via WinNAT → NAT gateway (outbound 443 – the agent needs unrestricted internet egress).

### D. Register the agent

1. In the agent console choose **Register** → device-code sign-in → subscription, RG, Storage Mover `sm-<prefix>`.
2. Portal → `sm-<prefix>` → **Registered agents** → `sm-agent01` = *Online*.

### E. Endpoints, project, job

1. **Storage endpoints → Source** → *SMB mount* → host `hotel-files.modernhotel.lab` (or `192.168.10.16`), share `HotelDocs`, credentials from Key Vault (username + password secrets; grant the Storage Mover identity **Key Vault Secrets User** when prompted).
2. **Target** → Azure file share from step A (portal assigns the needed role to Storage Mover).
3. **Projects → New** `hotel-wave0` → **Job definition** `hoteldocs` → source/target above, copy mode **Merge** (verify options) → agent `sm-agent01`.
4. **Start job**; watch *Job runs* (files scanned/copied/failed).

📸 *Screenshot placeholder: Storage Mover job run Succeeded – N files copied from \\hotel-files\HotelDocs.*

### F. Cut over

- Validate in **Storage browser** → file share content matches the source.
- Run the job once more just before cutover (delta), set the source share read-only, and point users to `\\<storage>.file.core.windows.net\<share>` (or Azure File Sync for hybrid caching).

## Fallback (no agent)

From hotel-files (outbound 445 permitted through the NAT gateway): mount the share with the storage key and `robocopy C:\Shares\HotelDocs Z:\ /MIR /COPY:DAT /R:1 /W:1`, or use AzCopy with a SAS.

## Cleanup / cost

Delete `sm-<prefix>` (agents/jobs), the agent VM on the host, and the storage account.

## Learn

- [Deploy an Azure Storage Mover agent](https://learn.microsoft.com/azure/storage-mover/agent-deploy)
- [Register an agent](https://learn.microsoft.com/azure/storage-mover/agent-register)
- [Storage Mover overview](https://learn.microsoft.com/azure/storage-mover/service-overview)
- [Create an SMB Azure file share](https://learn.microsoft.com/azure/storage/files/storage-how-to-create-file-share)
