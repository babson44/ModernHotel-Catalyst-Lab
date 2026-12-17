# 01c – Your apps: what runs where, URLs, and how to sign in

<!-- journey:header -->
<sub>🗺️ [Journey](START-HERE.md) › [1 Prepare](00-prereqs.md) › **2 Deploy** › [3 Discover](02-discover-appliance.md) › [4 Assess](04-assess-business-case.md) › [5 Plan waves](05-wave-planning.md) › [6 Migrate](05b-execute-waves.md) › [7 Code and AI](13-code-insights-modernize-cli.md)</sub>

| Stage | Needed for | Who | ⏳ Meanwhile you can |
|---|---|---|---|
| **2 Deploy** | 📖 Reference: keep it open for the rest of the lab | 👤 You | – |
<!-- /journey:header -->

Read this after [01b](01b-what-happens-step-by-step.md) section F says everything is **done**. It lists every app in the lab,
the server it runs on, the URLs to open, and how to sign in. Every command is **one line**, so it pastes cleanly through
Bastion. They are all safe to re-run. The only ones that change anything are C3/C3b (which set up a browser) and the `net use` line
(which saves a share sign-in).

> **Where do I run things?** Nearly everything happens **on the Hyper-V host `vm-mhcat-hv`** (you reach it with Bastion).
> The nested servers sit on a private network (`192.168.10.0/24`) inside the host, so **your laptop can't open them
> directly**. You can't reach `hotel-legacy-phys` from your laptop either. Use Bastion to get onto it, or open its website from the host.

---

## A. The 30-second picture

| # | Server | Where it lives | IP | What runs on it | Do you sign in to the app? |
|---|---|---|---|---|---|
| 1 | **hotel-web** | nested, Windows Server 2016 | 192.168.10.11 | **Hotel website**: ASP.NET MVC 5 on .NET Framework 4.8, in IIS | No. The site is anonymous |
| 2 | **hotel-svc** | nested, Windows Server 2016 | 192.168.10.12 | **Reservation service**: WCF (SOAP + REST) in IIS | No. Anonymous |
| 3 | **hotel-sql** | nested, Windows Server 2016 | 192.168.10.13 | **SQL Server 2016 SP2 Express**, database `HotelDb`, port 1433 | Yes. Windows sign-in, or SQL login `hotel_app` |
| 4 | **hotel-java** | nested, Ubuntu 22.04 | 192.168.10.14 | **Loyalty app**: Spring Boot 2.7 on Java 8, in Tomcat 9, port 8080 | No. Anonymous |
| 5 | **hotel-pg** | nested, Ubuntu 22.04 | 192.168.10.15 | **PostgreSQL 14**, database `loyalty`, port 5432 | Yes. Role `loyalty_app`, or `postgres` via sudo |
| 6 | **hotel-files** | nested, Windows Server 2016 | 192.168.10.16 | **File share** `\\hotel-files\HotelDocs` | Your Windows sign-in |
| 7 | **azmigrate-appliance** | nested, Windows Server | 192.168.10.20 | **Azure Migrate / Catalyst appliance** (config manager on port 44368) | Yes. You set its password in [02](02-discover-appliance.md) |
| 8 | **hotel-legacy-phys** | Azure VM, Windows Server 2016 ("physical") | 10.10.2.4 | **Hotel website, reporting copy**: same app, read-only, data from XML files | No. Anonymous |
| – | **vm-mhcat-hv** | Azure VM, Windows Server 2022 | 10.10.1.4 | The Hyper-V host that holds servers 1–7 | Bastion, `labadmin` |

How the apps talk to each other (this is what the appliance's dependency map will show you later):

```
 browser ──► hotel-web ──► hotel-svc ──► hotel-sql (HotelDb)
                  └──────────────────────► hotel-sql
 browser ──► hotel-java ─────────────────► hotel-pg (loyalty)
 users   ──► \\hotel-files\HotelDocs
 hotel-legacy-phys: standalone (reads local XML files, no database)
```

---

## B. Passwords: one place for all of them

| Account | Used for | Password |
|---|---|---|
| `labadmin` | Sign-in to **every** server: host, physical, all nested Windows and Linux servers | The admin password you typed in the deploy form. It is also Key Vault secret `lab-admin-password`. Can't sign in to the host to read it? Run `./scripts/Get-LabPassword.ps1 -ResourceGroup <rg>` in Cloud Shell |
| `hotel_app` (SQL login) | The hotel apps' connection to `HotelDb` | Key Vault secret `hotel-sql-app-password` (random) |
| `loyalty_app` (Postgres role) | The loyalty app's connection to `loyalty` | Key Vault secret `loyalty-pg-app-password` (random) |
| `Administrator` (appliance) | Sign-in to `azmigrate-appliance` | Whatever you set the first time you open it ([02](02-discover-appliance.md) step 3) |

**C1 – show all three secrets** (run on the **host** in PowerShell; it uses the host's managed identity, so you don't need `az login`):

```powershell
Import-Module C:\Lab\scripts\LabCommon.psm1 -DisableNameChecking; $kv=(Get-LabConfig).KeyVaultName; foreach($n in 'lab-admin-password','hotel-sql-app-password','loyalty-pg-app-password'){ '{0,-26} {1}' -f $n,(Get-LabSecret -VaultName $kv -Name $n) }
```

> The passwords appear on screen. That's fine for a lab, but don't screen-share while you run it.

**C1 from Cloud Shell** (no Bastion needed; same three secrets): `./scripts/Get-LabPassword.ps1 -ResourceGroup <rg> -All`. The portal's Key Vault **Secrets** blade often can't show them on MCAPS subscriptions. That's expected, see [99](99-troubleshooting.md#portal-cant-show-key-vault-secrets).

---

## C. Check every app in one go (on the host)

**C2a – call every app's health page.** Expect a status of 200 on every line.

```powershell
foreach($u in 'http://192.168.10.11/health?deep=true','http://192.168.10.12/ReservationService.svc/rest/health','http://192.168.10.14:8080/loyalty/actuator/health','http://10.10.2.4/health'){ try { $r=Invoke-WebRequest $u -UseBasicParsing -TimeoutSec 20; $b=$r.Content; if($b -is [byte[]]){$b=[Text.Encoding]::UTF8.GetString($b)}; $b=($b -replace '\s+',' ').Trim(); '{0,-58} {1}  {2}' -f $u,$r.StatusCode,$b.Substring(0,[Math]::Min(90,$b.Length)) } catch { '{0,-58} FAIL  {1}' -f $u,$_.Exception.Message } }
```

What good output looks like:

| URL | Good answer |
|---|---|
| hotel-web `/health?deep=true` | `OK mode=Sql app=HotelLegacy.Web rooms=…` (this proves web → SQL works) |
| hotel-svc `/rest/health` | `{"status":"OK", …}` |
| hotel-java `/actuator/health` | `{"status":"UP"}` |
| hotel-legacy-phys `/health` | `OK mode=Xml app=HotelLegacy.Web` |

**C2b – check that every port is open** (this also checks the server names resolve):

```powershell
foreach($t in @('hotel-web',80),@('hotel-svc',80),@('hotel-sql',1433),@('hotel-java',8080),@('hotel-java',22),@('hotel-pg',5432),@('hotel-pg',22),@('hotel-files',445),@('azmigrate-appliance',44368),@('10.10.2.4',80)){ $ok=Test-NetConnection $t[0] -Port $t[1] -InformationLevel Quiet -WarningAction SilentlyContinue; '{0,-20} {1,-6} {2}' -f $t[0],$t[1],$(if($ok){'OPEN'}else{'closed'}) }
```

Every line should say `OPEN`. The one exception is `azmigrate-appliance 44368`, which stays `closed` until you've done the appliance's first sign-in in [02](02-discover-appliance.md).

---

## D. A browser on the host

Windows Server 2022 **doesn't include Microsoft Edge**, and its built-in Internet Explorer blocks most pages
(*Enhanced Security Configuration*). Pick one of these options:

**C3 – install Edge** (recommended; takes about 2–4 minutes; downloads the official Edge for Business installer from Microsoft, then opens the hotel site):

```powershell
$ProgressPreference='SilentlyContinue'; [Net.ServicePointManager]::SecurityProtocol='Tls12'; $m="$env:TEMP\MicrosoftEdge.msi"; Invoke-WebRequest 'https://go.microsoft.com/fwlink/?LinkID=2093437' -OutFile $m -UseBasicParsing; Start-Process msiexec.exe -ArgumentList "/i `"$m`" /qn /norestart" -Wait; $e=@("${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe","$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1; if($e){ Start-Process $e 'http://hotel-web'; 'Edge installed - it is in the Start menu' } else { 'Edge not found - use Internet Explorer (C3b)' }
```

**C3b – or use Internet Explorer** (turns off IE Enhanced Security for administrators on the host only):

```powershell
Set-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Active Setup\Installed Components\{A509B1A7-37EF-4b3f-8CFC-4F3A74704073}' -Name IsInstalled -Value 0; 'IE Enhanced Security is off for admins - close and reopen Internet Explorer'
```

> Short names such as `http://hotel-web` work **only on the host**, because the host runs the lab's DNS (`modernhotel.lab`).
> The long form `http://hotel-web.modernhotel.lab` works too. If a name ever fails, use the IP address instead.

---

## E. App by app

### E1. Hotel website – `hotel-web` (the app you'll modernize to App Service)

| Open this (on the host) | What you see |
|---|---|
| **http://hotel-web/** | Home page, "Grand Azure Hotel" |
| http://hotel-web/Rooms | All rooms with their rates. Click one for details |
| http://hotel-web/Guests | Guest list. Try `http://hotel-web/Guests?search=mitchell` |
| http://hotel-web/Reservations | Reservations. Filter with `?status=Confirmed` |
| http://hotel-web/Reservations/Create | **Create a booking.** This writes to SQL, and the price comes from hotel-svc |
| http://hotel-web/health | `OK mode=Sql …` (a quick check) |
| http://hotel-web/health?deep=true | Also opens the database (a full check) |

- **App sign-in:** none.
- **Server sign-in:** RDP from the host with `mstsc /v:hotel-web` and user `hotel-web\labadmin`. You can also use Hyper-V Manager → double-click `hotel-web`.
- **Where things are:**
  - Site files: `C:\inetpub\hotelweb`.
  - IIS site: *Default Web Site*, app pool `HotelWeb`.
  - The connection string in `Web.config` is RSA-encrypted, which is a classic migration blocker to discover.
  - Business date is 2025-07-23 (the seed data is built around it).

### E2. Reservation service – `hotel-svc` (WCF, which you'll move to a container on AKS)

| Open this (on the host) | What you see |
|---|---|
| http://hotel-svc/ReservationService.svc | WCF service page |
| http://hotel-svc/ReservationService.svc?wsdl | The SOAP contract (WSDL) |
| http://hotel-svc/ReservationService.svc/rest/help | List of every REST operation |
| http://hotel-svc/ReservationService.svc/rest/health | JSON health |
| http://hotel-svc/ReservationService.svc/rest/rooms | Rooms as JSON |
| http://hotel-svc/ReservationService.svc/rest/reservations | Reservations as JSON |
| http://hotel-svc/ReservationService.svc/rest/rates/101?checkIn=2025-07-24&checkOut=2025-07-26&guests=2 | Price quote for room 101 |

> **Service page shows "internal error"?** In labs built before v0.1.5, the first two links (service page and WSDL)
> show *"The server was unable to process the request due to an internal error"*. The REST links and the website still
> work. There's a one-line fix in [99-troubleshooting.md](99-troubleshooting.md#hotel-svc-page-reservationservicesvc-says-unable-to-process-the-request-due-to-an-internal-error).

Try it from PowerShell on the host:

```powershell
Invoke-RestMethod 'http://192.168.10.12/ReservationService.svc/rest/rates/101?checkIn=2025-07-24&checkOut=2025-07-26&guests=2'
```

- **App sign-in:** none.
- **Server sign-in:** `mstsc /v:hotel-svc` with user `hotel-svc\labadmin`.
- **Where things are:** `C:\inetpub\hotelsvc`, app pool `HotelSvc`.
- **Endpoints:** SOAP (`basicHttpBinding`) at `/ReservationService.svc`, REST at `/ReservationService.svc/rest/...`, metadata at `/mex`.

### E3. Hotel database – `hotel-sql` (which you'll move to Azure SQL Managed Instance)

> **Do I have to do anything with the databases?** No. Both databases (`HotelDb` on hotel-sql and `loyalty` on hotel-pg)
> were created, filled with sample data, and checked by the smoke tests. The apps already use them. You only need database
> credentials once, when you add them to the Catalyst appliance during discovery
> ([02 §E](02-discover-appliance.md#e-add-guest-credentials-software-inventory-sql-web-apps-dependencies)).
> Everything below is for looking around.

| Item | Value |
|---|---|
| Server | `hotel-sql` (192.168.10.13), default instance, TCP **1433** |
| Database | **HotelDb**. Tables: `Rooms`, `RoomRates`, `Guests`, `Reservations` |
| Admin sign-in | **Windows authentication** as `labadmin` *on hotel-sql itself* (local Administrators are sysadmin). `sa` is disabled |
| App sign-in | SQL login **`hotel_app`** (read, write, execute). Password: Key Vault `hotel-sql-app-password` |

**C4 – query HotelDb from the host** (it uses `hotel_app`; nothing to install):

```powershell
Import-Module C:\Lab\scripts\LabCommon.psm1 -DisableNameChecking; $b=New-Object System.Data.SqlClient.SqlConnectionStringBuilder; $b['Data Source']='192.168.10.13'; $b['Initial Catalog']='HotelDb'; $b['User ID']='hotel_app'; $b['Password']=(Get-LabSecret -VaultName (Get-LabConfig).KeyVaultName -Name hotel-sql-app-password); $c=New-Object System.Data.SqlClient.SqlConnection $b.ConnectionString; $c.Open(); $q=$c.CreateCommand(); $q.CommandText='SELECT (SELECT COUNT(*) FROM dbo.Rooms) AS Rooms, (SELECT COUNT(*) FROM dbo.Guests) AS Guests, (SELECT COUNT(*) FROM dbo.Reservations) AS Reservations, @@VERSION AS SqlVersion'; $t=New-Object System.Data.DataTable; $t.Load($q.ExecuteReader()); $c.Close(); $t | Format-List
```

**C5 – query as admin, on hotel-sql itself** (RDP in with `mstsc /v:hotel-sql` as `hotel-sql\labadmin`, then open PowerShell):

```powershell
$c=New-Object System.Data.SqlClient.SqlConnection 'Server=localhost;Database=HotelDb;Integrated Security=True'; $c.Open(); $q=$c.CreateCommand(); $q.CommandText='SELECT t.name AS TableName, SUM(p.rows) AS Rows FROM sys.tables t JOIN sys.partitions p ON p.object_id=t.object_id AND p.index_id IN (0,1) GROUP BY t.name ORDER BY t.name'; $t=New-Object System.Data.DataTable; $t.Load($q.ExecuteReader()); $c.Close(); $t | Format-Table -AutoSize
```

**C5b – optional: a point-and-click tool (SQL Server Management Studio) on the host.** It installs SSMS 22 into
`C:\SSMS22`. A progress window opens; allow about 10–20 minutes and a few GB of disk:

```powershell
$ProgressPreference='SilentlyContinue'; [Net.ServicePointManager]::SecurityProtocol='Tls12'; $f="$env:TEMP\vs_SSMS.exe"; Invoke-WebRequest 'https://aka.ms/ssms/22/release/vs_SSMS.exe' -OutFile $f -UseBasicParsing; Start-Process $f -ArgumentList '--installPath C:\SSMS22 --passive --norestart --wait' -Wait; if(Test-Path C:\SSMS22\Common7\IDE\SSMS.exe){ 'SSMS installed - open it from the Start menu' } else { 'SSMS not found - run the line again' }
```

Then connect in one of two ways:

| Sign in as | How to open SSMS | Connect dialog |
|---|---|---|
| **The app** (read/write `HotelDb` only) | Start menu → *SQL Server Management Studio 22* | Server `hotel-sql` · Authentication **SQL Server Authentication** · Login `hotel_app` · Password from C1 (`hotel-sql-app-password`) · tick **Trust server certificate** |
| **Admin** (sysadmin, sees everything) | Run `runas /netonly /user:hotel-sql\labadmin C:\SSMS22\Common7\IDE\SSMS.exe` in PowerShell and type the lab password (nothing shows as you type) | Server `hotel-sql` · Authentication **Windows Authentication** · tick **Trust server certificate** |

The `runas /netonly` trick makes SSMS sign in to hotel-sql as that server's own `labadmin`. The host and hotel-sql
aren't in a domain, so that's what admin access needs. **Trust server certificate** is needed because SQL 2016 Express
uses a self-signed certificate. In SSMS, expand *Databases → HotelDb → Tables*, then right-click a table → *Select Top 1000 Rows*.

### E4. Loyalty app – `hotel-java` (which you'll move to Azure Container Apps on Java 21)

| Open this (on the host) | What you see |
|---|---|
| **http://hotel-java:8080/loyalty/** | Loyalty home page (members and rewards) |
| http://hotel-java:8080/loyalty/api/members | Members as JSON |
| http://hotel-java:8080/loyalty/api/members/james.mitchell@email.com | One member |
| http://hotel-java:8080/loyalty/api/rewards | Rewards catalogue |
| http://hotel-java:8080/loyalty/actuator/health | `{"status":"UP"}` |

Try the API from PowerShell on the host:

```powershell
Invoke-RestMethod http://192.168.10.14:8080/loyalty/api/members | Format-Table -AutoSize
```

- **App sign-in:** none.
- **Server sign-in:** from the host's PowerShell run `ssh labadmin@hotel-java`. The first time, type `yes` at the prompt, then enter the lab password.
- **Useful commands once you're in:**
  - `sudo systemctl status tomcat9`
  - `cat /etc/loyalty/application.properties` shows the app's config (the database URL and user)
  - `ls /var/lib/tomcat9/webapps` shows the `loyalty.war`
  - `sudo tail -n 50 /var/log/tomcat9/catalina.out`

### E5. Loyalty database – `hotel-pg` (assessed for Azure Database for PostgreSQL)

| Item | Value |
|---|---|
| Server | `hotel-pg` (192.168.10.15), port **5432** (open to the lab subnet) |
| Database | **loyalty**. Tables: `members`, `points_transactions`, `rewards` |
| Admin sign-in | `ssh labadmin@hotel-pg`, then `sudo -u postgres psql -d loyalty` |
| App sign-in | Role **`loyalty_app`** (owner of `loyalty`). Password: Key Vault `loyalty-pg-app-password` |

**C6 – query the loyalty database from the host** (it asks for the lab password):

```powershell
ssh -t labadmin@192.168.10.15 "sudo -u postgres psql -d loyalty -c 'SELECT email, tier, points_balance FROM members ORDER BY points_balance DESC;'"
```

**C6b – open a live database prompt (psql) to look around** (it asks for the lab password):

```powershell
ssh -t labadmin@192.168.10.15 "sudo -u postgres psql -d loyalty"
```

At the `loyalty=#` prompt, try these one at a time:

| Type | What it does |
|---|---|
| `\dt` | List the tables |
| `\d members` | Show the columns of `members` |
| `SELECT * FROM rewards;` | Show the rewards catalogue (SQL needs the `;` at the end) |
| `SELECT count(*) FROM points_transactions;` | Count points transactions |
| `\q` | Leave psql (then type `exit` to leave the server) |

**Prefer a point-and-click tool?** You can install pgAdmin from [pgadmin.org](https://www.pgadmin.org/download/pgadmin-4-windows/)
on the host and connect with: host `192.168.10.15`, port `5432`, database `loyalty`, user `loyalty_app`, password
from C1 (`loyalty-pg-app-password`). The server accepts password sign-ins from the whole lab network.

### E6. File share – `hotel-files` (which you'll move to Azure Files with Storage Mover)

| Item | Value |
|---|---|
| Share | **`\\hotel-files\HotelDocs`** (on disk: `C:\Shares\HotelDocs`) |
| Folders | Contracts, Events, Finance\Invoices, Finance\Reports, HR\Policies, Housekeeping, Marketing, Operations\Night-Audit |
| Access | Everyone: read. Administrators: full control |

To open it on the host, press **Win+R** and type `\\hotel-files\HotelDocs`. Or **C7 – list it from PowerShell**:

```powershell
Get-ChildItem \\192.168.10.16\HotelDocs -Recurse -File | Select-Object @{n='File';e={$_.FullName.Replace('\\192.168.10.16\HotelDocs\','')}}, Length, LastWriteTime | Format-Table -AutoSize
```

If Windows asks who you are, or says *access denied*, sign in to the share once and then run C7 again:

```powershell
net use \\192.168.10.16\HotelDocs /user:hotel-files\labadmin *
```

The `*` makes Windows ask for the password, so it never appears on screen.

### E7. Appliance – `azmigrate-appliance` (Azure Migrate / Catalyst discovery)

| Item | Value |
|---|---|
| Open the server | Hyper-V Manager → double-click **azmigrate-appliance** |
| First time | Accept the licence terms and set the local **Administrator** password (use the lab password to keep it simple). See [02](02-discover-appliance.md) |
| Config manager | **https://192.168.10.20:44368** (or `https://azmigrate-appliance:44368`) from the host. Accept the certificate warning. Windows sign-in box: **`192.168.10.20\Administrator`** + the appliance password. It's also on the appliance's own desktop. Not `mhcathvapp`: that's only its name in Azure |
| Buttons greyed out later | The appliance's Azure sign-in expired. Section 1 → **Login** again |

### E8. Reporting site – `hotel-legacy-phys` (the "physical" server, for agent-based migration)

The same hotel website, set up the way a small branch or reporting server often is: **read-only**, with data from local XML
files and no database. Its title says *"Grand Azure Hotel - Reporting (physical server)"*, and creating reservations is turned off.

| Where you are | Open |
|---|---|
| On the **host** | **http://10.10.2.4/**, plus `/Rooms`, `/Guests`, `/Reservations`, `/health` |
| On **hotel-legacy-phys** itself (Bastion → `labadmin`) | **http://localhost/**. Run C3b there first to make Internet Explorer usable |

**C8 – a quick check on hotel-legacy-phys itself** (no browser needed):

```powershell
$r=Invoke-WebRequest http://localhost/health -UseBasicParsing; $b=$r.Content; if($b -is [byte[]]){$b=[Text.Encoding]::UTF8.GetString($b)}; "$($r.StatusCode) $b"
```

- **Server sign-in:** Azure portal → `hotel-legacy-phys` → **Connect → Bastion**, then `labadmin` and the lab password.
- **Where things are:** site files in `C:\inetpub\hotelweb`, data in `C:\inetpub\hotelweb\App_Data\hotel-seed.xml`, setup files and logs in `C:\LabPhys`.

---

## F. Signing in to the servers: cheat sheet

| Server | From where | How | User |
|---|---|---|---|
| vm-mhcat-hv (host) | Azure portal | VM → Connect → **Bastion** | `labadmin` |
| hotel-legacy-phys | Azure portal | VM → Connect → **Bastion** | `labadmin` |
| hotel-web / hotel-svc / hotel-sql / hotel-files | host | `mstsc /v:hotel-web` (and so on), **or** Hyper-V Manager → double-click | `hotel-web\labadmin` (use that server's name) |
| hotel-java / hotel-pg | host (PowerShell) | `ssh labadmin@hotel-java` / `ssh labadmin@hotel-pg`, **or** Hyper-V Manager console | `labadmin` |
| azmigrate-appliance | host | Hyper-V Manager → double-click | `Administrator` (you set it) |

> The host also has an SSH key for the Linux servers at `C:\Lab\ssh\id_ed25519` (the setup uses it). The password is simpler for
> day-to-day use.

---

## G. What each app becomes later

| Today (on-prem) | Target in Azure | Doc |
|---|---|---|
| hotel-web (ASP.NET MVC 5) | App Service (modernized with GitHub Copilot) | [08](08-dotnet-to-appservice-copilot.md) |
| hotel-svc (WCF) | Modern .NET container on AKS | [09](09-wcf-to-aks.md) |
| hotel-sql (SQL 2016) | Azure SQL Managed Instance | [07](07-sql-to-sqlmi.md) |
| hotel-java (Spring Boot 2.7 / Java 8) | Java 21 / Spring Boot 3 on Container Apps | [10](10-java-to-aca.md) |
| hotel-pg (PostgreSQL 14) | Azure Database for PostgreSQL Flexible Server | [11](11-postgres-assessment.md) |
| hotel-files (SMB) | Azure Files | [12](12-files-to-azure-files.md) |
| All Windows servers | Azure VMs (lift and shift) | [06](06-lift-and-shift.md) |
| hotel-legacy-phys | Azure VM (agent-based) | [06b](06b-agent-based-physical.md) |
| Modernized hotel API | Foundry AI agent on top | [14](14-ai-agent-foundry.md) |

<!-- journey:footer -->

---

**✅ Done when:** you can open every hotel app from the Hyper-V host and you know where each password is.

| Previous | | Next |
|:---|:---:|---:|
| ⬅️ [01b – What happens, step by step](01b-what-happens-step-by-step.md) | 🗺️ [Journey](START-HERE.md) | [02 – Discover with the appliance](02-discover-appliance.md) ➡️ |
<!-- /journey:footer -->
