# 99 – Troubleshooting

<!-- journey:header -->
<sub>🗺️ [Journey](START-HERE.md) › [1 Prepare](00-prereqs.md) › [2 Deploy](01-deploy.md) › [3 Discover](02-discover-appliance.md) › [4 Assess](04-assess-business-case.md) › [5 Plan waves](05-wave-planning.md) › [6 Migrate](05b-execute-waves.md) › [7 Code and AI](13-code-insights-modernize-cli.md)</sub>
<!-- /journey:header -->

> Product: Azure Catalyst (formerly Azure Migrate). All host commands: Bastion RDP to `vm-<prefix>-hv` as `labadmin`, **elevated** PowerShell.

## Quick triage

| Symptom | First look |
|---|---|
| Portal deployment fails (red error, no host yet) | [Deployment fails before the bootstrap starts](#deployment-fails-before-the-bootstrap-starts) |
| Can't see the password in Key Vault | [Portal can't show Key Vault secrets](#portal-cant-show-key-vault-secrets) |
| Anything during deployment | `C:\Lab\LAB-STATUS.md`, `C:\Lab\state.json`, `C:\Lab\logs\<phase>.log` |
| Guest health | `Get-LabStatus.ps1` (VM state, heartbeat, IP, HTTP checks) |
| Custom Script Extension | Portal → VM → Extensions; `C:\WindowsAzure\Logs\Plugins\Microsoft.Compute.CustomScriptExtension\` |

## Deployment fails before the bootstrap starts

These are subscription problems, not lab problems. The preflight catches all of them: `pwsh ./scripts/Test-LabPrerequisites.ps1 -FindRegion`, then run the `Next:` line it prints ([README Step 0](../README.md#0-run-the-preflight-about-5-minutes-do-not-skip)). After fixing, **redeploy into the same resource group**. ARM skips what already exists.

### Subscription not registered for a feature or provider

| Error | Cause | Fix |
|---|---|---|
| `SubscriptionNotRegisteredForFeature` ... `Microsoft.Network/AllowBringYourOwnPublicIpAddress` (on `pip-bas-*` or `pip-ng-*`) | Microsoft internal / MCAPS subscriptions need this feature for **any** public IP | `-Fix` registers it. It shows *Pending* for 10-15 min; re-run the preflight until it says *Registered* (the script then re-registers `Microsoft.Network`), then redeploy |
| `MissingSubscriptionRegistration` / `The subscription is not registered to use namespace 'Microsoft.X'` | Resource provider not registered | `-Fix`, or `./scripts/Register-ResourceProviders.ps1` (Bash: `register-resource-providers.sh`) |

The full list is in [`scripts/lab-requirements.json`](../scripts/lab-requirements.json). `Microsoft.ServiceFabric` is not needed.

### VM size, capacity or quota

| Error | Fix |
|---|---|
| `SkuNotAvailable` / `NotAvailableForSubscription` / `AllocationFailed` / `ZonalAllocationFailed` | That size is blocked or out of capacity in the region. Pick another from [00b](00b-regions-and-sizes.md) (AMD `E16as_v5`, `E16s_v4`, `D32s_v5`, Lite `E8s_v5`, ...), or run `-FindRegion` |
| `QuotaExceeded` / `OperationNotAllowed ... exceeding approved ... Cores quota` | Request quota (portal → **Quotas** → Compute), or use a size from another family or the Lite profile |

### Blocked by policy

`RequestDisallowedByPolicy` names the policy assignment. Common ones: allowed locations, allowed VM sizes, "no public IPs". Choose another region or size, or ask the subscription owner for an exemption on the lab resource group. With no public IP allowed, deploy with `deployBastion=false` and reach the host another way (VPN or jump host).

## Bootstrap phase failed

1. Read the failing phase log, e.g. `C:\Lab\logs\Media.log`.
2. Fix the cause (see below), then resume – the state machine is idempotent and continues at the failed phase:
   ```powershell
   Start-ScheduledTask -TaskName ModernHotelLabBootstrap
   Get-Content C:\Lab\logs\*.log -Tail 20 -Wait
   ```
3. Phase order: `Disk → HyperV (reboot) → Network → Secrets → Media → GuestDisks → GuestVMs → WaitGuests → Workloads → SmokeTest → Appliance → Tools → Finalize`.

| Phase | Typical cause | Fix |
|---|---|---|
| `HyperV` | VM size without nested virtualization, or Security type Trusted Launch | Redeploy with a size from [00b](00b-regions-and-sizes.md) and Security type **Standard**. On a **v6** host, if Hyper-V won't start, switch to a v5 or v4 size (Hyper-V on v6 isn't validated yet) |
| `Secrets` | Host identity lacks Key Vault rights / RBAC propagation delay | Wait 5 min and resume |
| `Secrets` (HTTP 403 for ~30 min) | An Azure Policy (for example MCAPS `KeyVault_PublicNetwork_Modify`) set the vault's public network access to **Disabled** | The template adds private endpoint `pe-kv-<prefix>` and zone `privatelink.vaultcore.azure.net`. Check they exist, run `Resolve-DnsName <vault>.vault.azure.net` on the host (it should return `10.10.10.x`), then resume |
| `Media` | Slow/failed download | See [Downloads](#downloads-slow-or-failing) |
| `WaitGuests` | Guest didn't boot or no IP | See below |
| `Workloads` | Release asset missing (no `v0.1.0` release yet) or SQL/.NET installer download failed | Create the GitHub Release (see README), then resume. A failed workload never blocks other guests; see `Workloads.log` |

## Guest doesn't boot

- **No boot device / boot loop** (Windows guests built from an applied image): mount the VHDX and rebuild boot files:
  ```powershell
  $vhd = 'F:\Lab\vms\hotel-web\hotel-web.vhdx'          # adjust path
  Mount-VHD $vhd -Passthru | Get-Disk | Get-Partition | ft PartitionNumber,DriveLetter,Type,Size
  # assign letters if needed: W: = Windows partition, S: = EFI system partition
  # Use the APPLIED image's own bcdboot – the host's bcdboot fails against down-level images (c000003a)
  W:\Windows\System32\bcdboot.exe W:\Windows /s S: /f UEFI
  Dismount-VHD $vhd
  ```
- **Secure Boot** must be **off** (Catalyst Hyper-V migration doesn't support UEFI Secure Boot; Ubuntu also fails with the Windows template):
  ```powershell
  Set-VMFirmware -VMName hotel-web -EnableSecureBoot Off
  ```

## Guest has no IP

```powershell
Get-VM | Get-VMNetworkAdapter | ft VMName,SwitchName,IPAddresses,Status
Get-VMIntegrationService -VMName hotel-java | ft Name,Enabled,PrimaryStatusDescription
Enable-VMIntegrationService -VMName hotel-java -Name 'Key-Value Pair Exchange'
```

- IPs are reported through **KVP** – Linux needs `linux-cloud-tools-virtual` (`hv-kvp-daemon`); without it the guest may work but the host can't see the IP.
- Static IPs .11–.16; ping from the host: `Test-Connection 192.168.10.13`.
- Appliance uses **DHCP reservation** 192.168.10.20: `Get-DhcpServerv4Reservation -ScopeId 192.168.10.0`, `Get-DhcpServerv4Lease -ScopeId 192.168.10.0`. Restart the appliance NIC or VM after fixing.
- Switch/NAT: `Get-VMSwitch LabNAT`, `Get-NetNat LabNAT`, host vEthernet IP must be 192.168.10.1.

## Downloads slow or failing

- All URLs live in `scripts/host/LabManifest.psd1` (copy on the host – see LAB-STATUS.md). Override a URL (e.g. a mirror in your own storage account with SAS) and resume the task.
- Or pre-stage the file manually in `F:\Lab\media` (or `C:\Lab\tools`) with the **same file name**; the phase skips existing files.
- The appliance VHD zip (https://go.microsoft.com/fwlink/?linkid=2191848) is ~7.5 GB – allow 20–40 min.

## hotel-sql workload: "SQL Express bootstrapper did not produce SQLEXPR_x64_ENU.exe (exit -532462766)"

Labs built from **v0.1.1 or earlier** used the SQL Server Express bootstrapper (SSEI). It crashes with an unhandled .NET exception (`0xE0434352`) when run as SYSTEM from the scheduled task. From v0.1.2, the host downloads the SQL Server 2016 SP2 Express package directly; SQL 2019 Express is the fallback.

To fix a running lab, paste this **single line** into an elevated PowerShell on the host. It stages the package, then reinstalls only hotel-sql and re-runs the smoke tests:

```powershell
$d=(Get-Volume -FileSystemLabel LabData).DriveLetter; $p="${d}:\Lab\media\sql"; mkdir $p -Force | Out-Null; curl.exe -L --fail -o "$p\SQLEXPR_x64_ENU.exe" https://download.microsoft.com/download/4/1/A/41AD6EDE-9794-44E3-B3D5-A1AF62CD7A6F/sql16_sp2_dlc/en-us/SQLEXPR_x64_ENU.exe; powershell -ExecutionPolicy Bypass -File C:\Lab\scripts\Initialize-LabHost.ps1 -Mode Run -ResetPhase Workloads
```

On v0.1.1, `-ResetPhase Workloads` reinstalls every guest. Guests already installed are safe to redo but take longer. On v0.1.2 or later, add `-Guest hotel-sql` to redo only that server.

## Smoke test "hotel-java health" fails, but the app says `{"status":"UP"}`

In labs built before v0.1.3, this was a false alarm. Spring Boot labels its health response `application/vnd.spring-boot.actuator.v3+json`, and Windows PowerShell 5.1 returns that as raw bytes. If you call it yourself you'll see a column of numbers such as `123 34 115 ...`; that is `{"status":"UP"}`. From v0.1.3 the smoke test reads those bytes as text. To fix an older lab, refresh the host scripts (one line, as Administrator on the host), then re-run the affected step:

```powershell
foreach($f in 'Initialize-LabHost.ps1','LabCommon.psm1','LabManifest.psd1'){ curl.exe -sL --fail -o "C:\Lab\scripts\$f" "https://raw.githubusercontent.com/babson44/ModernHotel-Catalyst-Lab/v0.1.3/scripts/host/$f" }; powershell -ExecutionPolicy Bypass -File C:\Lab\scripts\Initialize-LabHost.ps1 -Mode Run -ResetPhase SmokeTest
```

## `hotel-legacy-phys` setup fails: "not a valid value for the Mode variable"

P1 (doc 01b, section E2) shows `"Status": "Failed"` with:
`The variable cannot be validated because the value System.Xml.XmlElement is not a valid value for the Mode variable.`

This was a bug in labs built before v0.1.4. PowerShell variable names are case-insensitive, so the step that switches the
website to XML mode reused the script's own `$Mode` setting (which only accepts `Register` or `Run`). Remote management
and .NET 4.8 were already done; only the website step failed. To fix an older lab, sign in to `hotel-legacy-phys`
with Bastion, open Windows PowerShell **as Administrator** and paste this one line. It replaces the setup script with
the fixed one and resumes the setup task (finished steps are skipped):

```powershell
[Net.ServicePointManager]::SecurityProtocol='Tls12'; Invoke-WebRequest -UseBasicParsing -Uri https://raw.githubusercontent.com/babson44/ModernHotel-Catalyst-Lab/v0.1.4/scripts/physical/Initialize-PhysicalServer.ps1 -OutFile C:\LabPhys\Initialize-PhysicalServer.ps1; Start-ScheduledTask -TaskName ModernHotelPhysicalSetup; "Fixed script downloaded and setup restarted. Wait ~3 minutes, then run P1 again."
```

After 2–5 minutes P1 should show `"Status": "Completed"` and `Website: OK`. You can watch it with P2.
## hotel-svc page `/ReservationService.svc` says "unable to process the request due to an internal error"

The REST URLs (`/ReservationService.svc/rest/...`) and the website work fine; only the WCF service page, `?wsdl` and
`?singleWsdl` fail. This was a bug in labs built before v0.1.5. The SOAP and REST contracts both had operations named
`Health`, `GetRooms` and so on in the same XML namespace, so WCF could not generate the WSDL.
The fix renames the REST operations internally; no URL changes.

To fix an older lab, run this one line in PowerShell **on the host** (`vm-mhcat-hv`). It downloads the v0.1.5
service package, copies the one fixed file (`HotelLegacy.Contracts.dll`) into hotel-svc and restarts the service:

```powershell
$ProgressPreference='SilentlyContinue'; [Net.ServicePointManager]::SecurityProtocol='Tls12'; Import-Module C:\Lab\scripts\LabCommon.psm1 -DisableNameChecking; $z="$env:TEMP\hotel-svc-legacy.zip"; $x="$env:TEMP\hotel-svc-fix"; Invoke-WebRequest https://github.com/babson44/ModernHotel-Catalyst-Lab/releases/download/v0.1.5/hotel-svc-legacy.zip -OutFile $z -UseBasicParsing; Remove-Item $x -Recurse -Force -ErrorAction SilentlyContinue; Expand-Archive $z $x; $s=New-PSSession -VMName hotel-svc -Credential (Get-LabGuestCredential -ComputerName hotel-svc); Copy-Item -ToSession $s "$x\bin\HotelLegacy.Contracts.dll" -Destination C:\inetpub\hotelsvc\bin\ -Force; Invoke-Command -Session $s { Import-Module WebAdministration; Restart-WebAppPool -Name HotelSvc }; Remove-PSSession $s; foreach($u in 'http://192.168.10.12/ReservationService.svc','http://192.168.10.12/ReservationService.svc?wsdl','http://192.168.10.12/ReservationService.svc/rest/health'){ try { '{0,-60} {1}' -f $u,(Invoke-WebRequest $u -UseBasicParsing -TimeoutSec 60).StatusCode } catch { '{0,-60} FAIL {1}' -f $u,$_.Exception.Message } }
```

All three lines should end in `200`. Refresh `http://hotel-svc/ReservationService.svc` in Edge and you'll see the
"You have created a service" page.

## Appliance can't reach the Hyper-V host

Always use the **IP `192.168.10.1`** as the discovery source.

On the **host**:
```powershell
Enable-PSRemoting -Force -SkipNetworkProfileCheck
New-NetFirewallRule -DisplayName 'Lab WinRM 5985' -Direction Inbound -Protocol TCP -LocalPort 5985 -RemoteAddress 192.168.10.0/24 -Action Allow
Set-ItemProperty HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System LocalAccountTokenFilterPolicy 1
```
On the **appliance** (PowerShell as admin):
```powershell
Set-Item WSMan:\localhost\Client\TrustedHosts -Value '192.168.10.*' -Concatenate -Force
Test-WSMan 192.168.10.1
```
Credentials: `HV-HOST01\labadmin` (or `.\labadmin`). The account must be local admin on the host (it is).

## Appliance config manager won't open or is read-only

| What you see | Why | Fix |
|---|---|---|
| `https://mhcathvapp:44368` → *DNS_PROBE_FINISHED_NXDOMAIN* | `mhcathvapp` is the appliance's name **in Azure**, not on the lab network | Use **`https://192.168.10.20:44368`** (or `https://azmigrate-appliance:44368`) |
| Certificate warning | The appliance uses a self-signed certificate | **Advanced → Continue** |
| Windows box *Sign in to access this site* | The page is protected by the appliance's own Windows account | User **`192.168.10.20\Administrator`**, password = the one you set at the appliance's first start ([02 §B](02-discover-appliance.md#b-finish-the-appliance-oobe); the docs suggest the lab password). `labadmin` doesn't exist on the appliance |
| **Add credentials** greyed out, *"The Azure user account was logged out"*, discovery-source table says *"Either the Azure login has expired…"* | The appliance's Azure sign-in expired. Discovery is still running | Section 1 → **Login** → device-code sign-in with your Azure account. The buttons come back |
| Sign-in box keeps rejecting the password | Wrong appliance password | Hyper-V Manager on the host → double-click **azmigrate-appliance** and try the password on its console. The config manager is also open on its desktop |

## Appliance name rejected: "must be between 3-14 characters"

Use a short name such as **`mhcathvapp`** (10 characters). Older docs said `mhcat-hv-appliance`, which is 18 characters and too long.

## Generate key spins forever

**Symptom:** In the portal you go to Discover → *Yes, with Hyper-V*, type a name and click **Generate key**. The spinner never stops, and no new resources appear in the resource group.

**Cause:** The lab's template (before v0.1.6) created the project `migr-<prefix>` without its three server *solutions*: Assessment, Discovery and Migration. A project created in the portal gets these automatically. Without them, key generation has nothing to attach the appliance to. To check, run this command; it shows `[]` on an affected lab:

```bash
az rest --method get --url "https://management.azure.com/subscriptions/<sub-id>/resourceGroups/<rg>/providers/Microsoft.Migrate/migrateProjects/migr-<prefix>/solutions?api-version=2020-05-01" --query "value[].name"
```

**Fix (about 1 minute, no redeploy).** Run this in **Azure Cloud Shell → Bash**. It adds the three solutions to your existing project, and nothing else changes:

```bash
SUB=$(az account show --query id -o tsv)
RG=<your-resource-group>          # e.g. Catalyst03-rg
PROJ=migr-mhcat                   # migr-<prefix>
BASE="https://management.azure.com/subscriptions/$SUB/resourceGroups/$RG/providers/Microsoft.Migrate/migrateProjects/$PROJ/solutions"
for s in "Servers-Assessment-ServerAssessment ServerAssessment Assessment Active" \
         "Servers-Discovery-ServerDiscovery ServerDiscovery Discovery Inactive" \
         "Servers-Migration-ServerMigration ServerMigration Migration Active"; do
  set -- $s
  az rest --method put --url "$BASE/$1?api-version=2020-05-01" \
    --body "{\"properties\":{\"tool\":\"$2\",\"purpose\":\"$3\",\"goal\":\"Servers\",\"status\":\"$4\"}}" \
    --query name -o tsv
done
```

You should see the three solution names printed. Then **close the portal tab** (the stuck blade doesn't recover), reopen the project, and run Discover → Generate key again with a name of 14 characters or fewer.

Still stuck after the fix? Use **Azure Catalyst → Create project** in the same resource group, and do discovery from that new project instead. Also check the portal's bell icon (Notifications) and the resource group's **Activity log**, which show errors such as a policy blocking Key Vault creation.

## Guest discovery issues

| Problem | Fix |
|---|---|
| Linux software inventory / dependencies empty | `labadmin` needs sudo without password: `sudo -n true` on hotel-java/hotel-pg must succeed |
| Windows guests "access denied" | WinRM 5985 open, `LocalAccountTokenFilterPolicy=1` (set by the guest scripts), user `labadmin` |
| SQL not discovered | Windows auth needs `labadmin` to be sysadmin; otherwise add a SQL-auth discovery login (`sa` is disabled) |
| No dependencies | See [Dependency map shows only hotel-java → hotel-pg](#dependency-map-shows-only-hotel-java--hotel-pg) |

## Dependency map shows only hotel-java → hotel-pg

**Symptoms:**
- **Discover → Dependency analysis** shows one arrow, hotel-java → hotel-pg, and nothing for hotel-web, hotel-svc or hotel-sql.
- **Action center** shows **60006 "Server reachable but access denied"** on **azmigrate-appliance**, and the page says "6 out of 7 discovered servers".

**Why:**
- **Agentless dependency analysis takes snapshots; it doesn't record traffic.** Every 5 minutes the appliance lists the connections open on each server, and it uploads them every 6 hours.
  - Tomcat keeps a permanent pool of PostgreSQL connections, so java → pg is always captured.
  - hotel-web and hotel-svc only open SQL and HTTP connections while someone is using the site. With nobody browsing, there's nothing to see.
- **60006 is the appliance itself.** It's a Hyper-V guest, so it's discovered, but `labadmin` isn't an admin on its Windows. It's not part of the hotel and is never migrated. **Ignore it.** Optional, to clear it: on the appliance (`https://192.168.10.20:44368`) → Step 3 → **Add credentials** → *Windows (Non-domain)*, friendly name `applianceauth`, user `Administrator`, and the password you set for the appliance in [02 §B](02-discover-appliance.md#b-finish-the-appliance-oobe). Save, then **Revalidate**.

**Fix: run the traffic generator on the host.** It's read-only: it requests price quotes, the Rooms and Guests pages and the loyalty member list every 30 s, and writes no bookings. Labs from **v0.1.7** install it automatically, so just check it's running:

```powershell
Get-ScheduledTask -TaskName ModernHotelTraffic | Select-Object TaskName, State     # State should be Running
Get-Content C:\Lab\logs\traffic.log -Tail 5                                        # ok=... fail=0 every ~10 min
```

Older labs (no task): in an **Administrator PowerShell on the host**, download the script and install it:

```powershell
$u = 'https://raw.githubusercontent.com/babson44/ModernHotel-Catalyst-Lab/main/scripts/Start-HotelTraffic.ps1'
Invoke-WebRequest -Uri $u -OutFile C:\Lab\scripts\Start-HotelTraffic.ps1 -UseBasicParsing
& C:\Lab\scripts\Start-HotelTraffic.ps1 -Install
```

Then:
1. Wait **6–24 hours**. The data is uploaded in 6-hour batches.
2. In **Dependency analysis**, set the time range to **Last 7 days** and select **hotel-web**.
3. Expect hotel-web → hotel-sql:1433, hotel-web → hotel-svc:80, hotel-svc → hotel-sql:1433 and hotel-java → hotel-pg:5432.
4. The traffic comes from the host (192.168.10.1), which isn't a discovered server. Those inbound arrows show as **unresolved** and are hidden by the default *Resolvable* filter, which is fine.

Stop or remove the generator (for example, before a migration cutover test): `Stop-ScheduledTask ModernHotelTraffic`, or `& C:\Lab\scripts\Start-HotelTraffic.ps1 -Uninstall`.

## PostgreSQL not discovered by the appliance

**Symptoms:**
- **Action center** shows **91106** *"Azure Migrate requires valid list of credentials to read the relevant data from the PostgreSQL instance"* (details: *Null or Empty credentials list received*). That means no PostgreSQL credential was added on the appliance.
- **Discover → Databases** shows no PostgreSQL entry.
- The `pgauth` credential shows *password authentication failed* or *role "catalyst_discovery" does not exist*.
- The assessment in [04](04-assess-business-case.md) / [11](11-postgres-assessment.md) has no PostgreSQL workload.

**Why:** Catalyst discovers PostgreSQL **only** with a PostgreSQL credential on the appliance. Linux SSH credentials aren't enough. The account needs `CONNECT`, `pg_read_all_settings`, `pg_read_all_stats`/`pg_monitor` and `USAGE` on schemas.

**Fix:**
1. Labs deployed with **v0.1.6+** already have the read-only role `catalyst_discovery`, with the lab password. Older labs: create it once (below).
2. On the appliance (`https://192.168.10.20:44368`, sign in as `192.168.10.20\Administrator`) → section 2, Step 3 → **Add credentials** → type **PostgreSQL Server**, friendly name `pgauth`, user `catalyst_discovery`, lab password → **Save**. Greyed out? Click **Login** in section 1 first.
3. Check reachability from the appliance (PowerShell on the appliance's desktop): `Test-NetConnection 192.168.10.15 -Port 5432` should return `TcpTestSucceeded : True`. The lab already allows `192.168.10.0/24` in `pg_hba.conf` and listens on all addresses.
4. Wait for the next discovery cycle (PostgreSQL configuration is refreshed about every 24 h; the first result usually appears within a few hours).

### One-time fix for labs deployed before v0.1.6 (creates `catalyst_discovery`)

Run this on **HV-HOST01** (Bastion → PowerShell). It connects to hotel-pg over SSH and creates a **read-only** PostgreSQL login that can only read settings and statistics. It can't read or change hotel data.

```powershell
ssh labadmin@192.168.10.15
```

Type the lab password if asked. First check whether the role already exists (no output = it doesn't):

```bash
cd /tmp
sudo -u postgres psql -tAc "SELECT rolname FROM pg_roles WHERE rolname='catalyst_discovery'"
```

> `cd /tmp` avoids a harmless *could not change directory to "/home/labadmin"* warning. If you copy the command by hand, keep the closing `"`. Without it bash waits at a `>` prompt; press **Ctrl+C** and paste again.

If there was no output, open `psql`:

```bash
sudo -u postgres psql
```

The prompt changes to `postgres=#`. Paste this, **replacing `<lab password>`** with your lab password (keep the single quotes):

```sql
CREATE ROLE catalyst_discovery LOGIN PASSWORD '<lab password>';
GRANT pg_read_all_settings, pg_read_all_stats, pg_monitor TO catalyst_discovery;
GRANT CONNECT ON DATABASE postgres, loyalty TO catalyst_discovery;
\c loyalty
GRANT USAGE ON SCHEMA public TO catalyst_discovery;
\q
```

Run the check command again: it should print `catalyst_discovery`. Type `exit` to leave hotel-pg, then add `pgauth` on the appliance (step 2 above).

> If your password contains a single quote `'`, type it twice inside the quotes (e.g. `Pa''ss`).

## Replication provider registration errors

- Key file expired (valid ~5 days) → download a new one from the portal.
- Host already registered to another vault/project → remove it in the old project, uninstall *Microsoft Azure Site Recovery Provider*, rerun `Register-ReplicationProvider.ps1 -KeyFilePath <file>`.
- Check time sync (`w32tm /resync`) and outbound 443 (NAT gateway).
- Logs: `C:\ProgramData\ASRLogs\`, `C:\ProgramData\ASRSetupLogs\`.
- Never install the provider on the **discovery appliance** VM.

## Where are the lab credentials?

- Admin password: Key Vault secret `lab-admin-password` (host and every guest). It is the password you typed at deploy time. Recover it with `./scripts/Get-LabPassword.ps1 -ResourceGroup <rg>` (see below).
- hotel-web / hotel-svc: the SQL app login lives in `Web.config` `<connectionStrings>`, **encrypted** with `aspnet_regiis -pef` (RSA machine key). To read it on the guest as an admin, run `aspnet_regiis -pdf connectionStrings C:\inetpub\hotelweb`, then re-encrypt it with `-pef`.
- hotel-java: the PostgreSQL password is in `/etc/loyalty/application.properties` (`root:tomcat 0640`). **This is a known lab limitation:** it is plaintext on a disposable guest. The modernized ACA version (doc 10) uses managed identity / Key Vault instead.

## Portal can't show Key Vault secrets

**Symptom:** in the portal, `kv-<prefix>-…` → **Secrets** shows *"Public network access is disabled and request is not from a trusted service nor via an approved private link"*, or *"The operation is not allowed by RBAC"*.

| Message | Why | Fix |
|---|---|---|
| *Public network access is disabled* | A policy (MCAPS `KeyVault_PublicNetwork_Modify`) disabled the vault's public access after deployment. The portal reads secrets **from your browser**, not through Bastion, so it can't use the private endpoint. Enabling public access or adding your IP doesn't help for long: the policy reverts it. | Use `./scripts/Get-LabPassword.ps1 -ResourceGroup <rg>` in Cloud Shell. It runs on the host, which reads the vault through `pe-kv-<prefix>`. Or Bastion to the host and run C1 in [01c](01c-apps-and-access.md#b-passwords-one-place-for-all-of-them). |
| *Not allowed by RBAC* | You don't have **Key Vault Secrets User** on the vault. Since v0.1.9 the deployer gets it automatically; older deployments only granted it when `userPrincipalId` was set. | Assign yourself *Key Vault Secrets User* on the vault (IAM), or use `Get-LabPassword.ps1`, which doesn't need it. |

Don't use **Reset password** on `vm-<prefix>-hv`: it changes only the host, and the nested servers and the Key Vault secret keep the original password.

## Host stopped (auto-shutdown)

Start `vm-<prefix>-hv` (portal or `az vm start -g <rg> -n vm-<prefix>-hv`), Bastion in, run `Start-Lab.ps1`. Change the time with `autoShutdownTime` or in the VM's **Auto-shutdown** blade.

## Cost cleanup

```bash
azd down --purge            # azd deployments
# or
az group delete -n <rg> --yes
az keyvault purge -n kv-<prefix>-<uniq>     # if soft-deleted and you redeploy with the same name
```

Before deleting: **disable replication** for replicated items (Recovery Services vault refuses deletion otherwise), delete optional targets (SQL MI, AKS, ACA, App Service, PostgreSQL, Storage, replication appliance, Storage Mover), and remove the **Entra app registrations** created by appliance registration (named after the appliance).

## Learn

- [Troubleshoot the appliance](https://learn.microsoft.com/azure/migrate/troubleshoot-appliance)
- [Troubleshoot discovery](https://learn.microsoft.com/azure/migrate/troubleshoot-discovery)
- [Troubleshoot replication](https://learn.microsoft.com/azure/migrate/troubleshoot-changed-block-tracking-replication)

<!-- journey:footer -->

---

| Previous | | Next |
|:---|:---:|---:|
| ⬅️ [Start here](START-HERE.md) | 🗺️ [Journey](START-HERE.md) | [Reference](reference.md) ➡️ |
<!-- /journey:footer -->
