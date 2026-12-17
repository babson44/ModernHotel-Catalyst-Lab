# 12 – SMB file share → Azure Files with Azure Storage Mover

<!-- journey:header -->
<sub>🗺️ [Journey](START-HERE.md) › [1 Prepare](00-prereqs.md) › [2 Deploy](01-deploy.md) › [3 Discover](02-discover-appliance.md) › [4 Assess](04-assess-business-case.md) › [5 Plan waves](05-wave-planning.md) › **6 Migrate** › [7 Code and AI](13-code-insights-modernize-cli.md)</sub>

| Stage | Needed for | Who | ⏳ Meanwhile you can |
|---|---|---|---|
| **6 Migrate** | 🟢 Deep dive for **Wave 0** · path B | 👤 You + Catalyst (Storage Mover) | – |
<!-- /journey:header -->

> **Goal:** move `\\hotel-files\HotelDocs` to an **Azure file share** using **Azure Storage Mover**, with the agent running as a VM on the lab's Hyper-V host.
> **Time:** 45–60 min.
> **Product:** Azure Catalyst (formerly Azure Migrate) + Azure Storage Mover.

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
| Source credentials | `labadmin` / lab password, stored as `hotelfiles-smb-username` / `hotelfiles-smb-password` in the migration Key Vault `kv<prefix>mig…` |
| Agent | VM **`sm-agent01`** on `HV-HOST01`, switch `LabNAT`, IP from the host DHCP scope (usually **192.168.10.10x**), printed by the script. Image preloaded in `F:\Lab\tools` by the bootstrap |
| Storage Mover | `smover-<prefix>`. It goes in **eastus2** if your lab region doesn't support Storage Mover (only the control plane; data goes straight to your storage account) |
| Target | storage account `st<prefix>files…` + share `hoteldocs` |

> **Two ways to run this:** as **Wave 0** of your Catalyst wave plan ([05b](05b-execute-waves.md#wave-0--pilot-hoteldocs--azure-files)),
> where Catalyst creates the endpoints and job from *Configure parameters*, or **directly in Storage Mover** (steps E–F below).
> Steps A–D are the same for both.

## Steps

### A–C. Deploy the target, Storage Mover, Key Vault and the agent VM (one command)

From a clone of the repo (or Cloud Shell → PowerShell):

```powershell
./scripts/Deploy-WaveTargets.ps1 -Wave 0 -ResourceGroup <your-lab-rg>
```

It asks for the lab password (for the SMB credential secret) and then:
1. deploys `targets/storage-files.bicep` (storage account, `hoteldocs` share, Storage Mover + project `hotel-files`);
2. deploys `targets/migration-vault.bicep` with the two SMB secrets. The Catalyst project identity can read them;
3. gives the Catalyst project identity **Contributor** on the RG, which wave execution needs;
4. starts the Hyper-V host if needed and runs `C:\Lab\scripts\New-StorageMoverAgent.ps1` on it, which creates the Gen1
   VM `sm-agent01` (4 vCPU / 8 GB) from the agent image.

At the end it prints a values table (Storage Mover ID, region, vault secret URIs, storage account ID).

<details><summary>Doing it by hand instead</summary>

```bash
az deployment group create -g <rg> -f targets/storage-files.bicep -p namePrefix=<prefix>
```
Then on the host (RDP via Bastion), in an elevated PowerShell: `C:\Lab\scripts\New-StorageMoverAgent.ps1`.
Store the SMB user/password as secrets in a Key Vault you can reach, or type them in the endpoint.
</details>

### D. Register the agent

1. On the host, open PowerShell → `ssh admin@<agent IP>` → `yes`. To find the IP: `(Get-VMNetworkAdapter -VMName sm-agent01).IPAddresses`, or Hyper-V Manager → `sm-agent01` → **Networking** tab.
2. Log in with `admin` / `admin`, then **change the password** when asked. Write it down: it can't be recovered.
3. Menu **4) Register**:

   | Prompt | Answer |
   |---|---|
   | Azure region | the Storage Mover region from the values table (e.g. `eastus2`) |
   | Private Link Scope | empty (Enter) |
   | Subscription / Resource group | yours |
   | Storage Mover | `smover-<prefix>` |
   | Agent name | `sm-agent01` |
   | Sign in | device code at `https://microsoft.com/devicelogin` |

4. Portal → `smover-<prefix>` → **Registered agents** → `sm-agent01` = *Online*.

> An agent can't be registered again after you unregister it. To start over: `New-StorageMoverAgent.ps1 -Remove` and then run it again.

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

`./scripts/Deploy-WaveTargets.ps1 -Wave 0 -ResourceGroup <rg> -Remove` unregisters the agent and removes the agent VM, Storage Mover and storage account.

## Learn

- [Deploy an Azure Storage Mover agent](https://learn.microsoft.com/azure/storage-mover/agent-deploy)
- [Register an agent](https://learn.microsoft.com/azure/storage-mover/agent-register)
- [Storage Mover overview](https://learn.microsoft.com/azure/storage-mover/service-overview)
- [Create an SMB Azure file share](https://learn.microsoft.com/azure/storage/files/storage-how-to-create-file-share)

<!-- journey:footer -->

---

**✅ Done when:** the `hoteldocs` share in Azure matches `\\hotel-files\HotelDocs`.

| Previous | | Next |
|:---|:---:|---:|
| ↩️ [Back to Wave 0](05b-execute-waves.md#wave-0) | 🗺️ [Journey](START-HERE.md) | [13 – Code insights and Modernize CLI](13-code-insights-modernize-cli.md) ➡️ |
<!-- /journey:footer -->
