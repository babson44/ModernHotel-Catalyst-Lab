# 04 – Assess & build the business case

<!-- journey:header -->
<sub>🗺️ [Journey](START-HERE.md) › [1 Prepare](00-prereqs.md) › [2 Deploy](01-deploy.md) › [3 Discover](02-discover-appliance.md) › **4 Assess** › [5 Plan waves](05-wave-planning.md) › [6 Migrate](05b-execute-waves.md) › [7 Code and AI](13-code-insights-modernize-cli.md)</sub>

| Stage | Needed for | Who | ⏳ Meanwhile you can |
|---|---|---|---|
| **4 Assess** | 🟢 Required · paths A, B (path A ends here) | 👤 You + Catalyst | For performance-based sizing let discovery run ≥ 1 day; do path C meanwhile |
<!-- /journey:header -->

> **Goal:** turn discovery into decisions:
> - group the six guests into one **application** (`GrandAzureHotel`)
> - run **one assessment** that covers the servers, SQL Server, web apps and PostgreSQL
> - build a **business case** that highlights **end-of-support** risk
> - optionally, ask the **Catalyst agent** questions
>
> **Time:** 45–60 min of clicking. Assessments compute in minutes. For performance-based sizing and the business case, Microsoft recommends **at least 1 day** of collected data.
> **Product:** Azure Catalyst (formerly Azure Migrate).

## Is this the right next step?

**Yes.** After discovery, Catalyst follows the left menu top to bottom: **Discover → Decide → Plan → Execute**.

| Left-menu section | What you do there | Lab doc |
|---|---|---|
| **Discover** | All inventory, **Applications**, Dependency analysis, Infrastructure, Databases, Web apps | 02 (done), **04 A–B** |
| **Plan** | **Assessments**, Application design, Wave plan (also reachable from each assessment path card → *Generate / View wave plan*) | **04 C–D**, [05](05-wave-planning.md) |
| **Decide** | **Business case**, Software recommendations, Security Insights, Decision briefings | **04 E–F** |
| **Execute** | Waves, Migrations | [05](05-wave-planning.md), [06](06-lift-and-shift.md), [06b](06b-agent-based-physical.md) |
| **Manage** | Appliances, Properties, Cost assumptions, Infrastructure servers, **Server replication**, Jobs, Events | [06](06-lift-and-shift.md) |

> **What changed from classic Azure Migrate:** Catalyst has **no "Groups" page** and **no "Assess → Azure VM / Azure SQL / Web apps" menu**. You now:
> 1. Group servers into an **Application** (Discover → Applications).
> 2. Create **one assessment** that covers every workload type at once (Plan → Assessments → **Create assessment** → **Add applications**). This is the only entry point; Discover → Applications has no assessment button.
>
> The business case is under **Decide**, even though you build it after the assessment.

## Feature status

| Capability | Status |
|---|---|
| Applications (create / auto discover / import) | GA – check the portal for a *Preview* tag |
| Cross-workload assessment (servers + SQL + web apps in one assessment) | GA |
| PostgreSQL in assessments | **Preview** – needs the `pgauth` credential from [02 §E](02-discover-appliance.md#e-add-guest-credentials-software-inventory-sql-web-apps-dependencies) |
| Business case (PaaS preferred / Lift and shift paths, Azure Value Uplift) | GA |
| Catalyst agent | **Conflict** – see [below](#catalyst-agent) |

## Prerequisites

- Discovery finished in [02](02-discover-appliance.md). **Discover → Infrastructure** lists the six guests.
- Ideally 24 h or more since discovery started. Assessments work sooner, but performance-based results then show a low **confidence rating**.

> **What about `hotel-legacy-phys`?** It won't be in the inventory. The Hyper-V appliance only sees VMs on HV-HOST01, and `hotel-legacy-phys` is a separate "physical" server. It is migrated in [06b](06b-agent-based-physical.md) with the replication appliance. That is expected.

## Steps

### A. Check what Catalyst found (Discover)

Open the project: [portal.azure.com](https://portal.azure.com) → search **Azure Catalyst** → **All projects** → **`migr-<prefix>`**.

**A1. Infrastructure.** In the left menu, select **Discover → Infrastructure**. Expect 6 servers (the appliance may also show):

| Server | OS | Support status to look for |
|---|---|---|
| hotel-web, hotel-svc, hotel-sql, hotel-files | Windows Server 2016 | Mainstream ended. **Extended support ends 12 Jan 2027.** |
| hotel-java, hotel-pg | Ubuntu 22.04 | Supported |

**A2. Databases.** Select **Discover → Databases**. Expect:
- `hotel-sql\MSSQLSERVER`: SQL Server **2016** (out of extended support since 14 Jul 2026), database `HotelDb`
- PostgreSQL 14 on hotel-pg, **only if** you added `pgauth`

**A3. Web apps.** Select **Discover → Web apps**. Expect:
- IIS: hotel-web (ASP.NET MVC) and hotel-svc (WCF)
- Tomcat: `loyalty` (Java)

**A4. Dependencies.** Select **Discover → Dependency analysis**, then pick **hotel-web**. Expected arrows:
- hotel-web → hotel-sql:1433
- hotel-web → hotel-svc:80
- hotel-svc → hotel-sql:1433
- hotel-java → hotel-pg:5432

> Something missing?
> - SQL, web apps and PostgreSQL appear **a few hours** after the servers.
> - **Only hotel-java → hotel-pg on the map?** The Windows tiers only show up while the app is in use. Check that task `ModernHotelTraffic` is running on the host, set the time range to **Last 7 days**, and allow 6–24 h. See [99 → Dependency map](99-troubleshooting.md#dependency-map-shows-only-hotel-java--hotel-pg).
> - **60006 "access denied" on azmigrate-appliance** in Action center: harmless. That's the appliance discovering itself, and you won't migrate it.
> - PostgreSQL missing: see [99](99-troubleshooting.md#postgresql-not-discovered-by-the-appliance).

### B. Create the application `GrandAzureHotel` (replaces "Groups")

An **application** is a named set of workloads (servers, databases, web apps) that belong together. Assessments, the business case and wave planning can then work on the whole hotel at once.

**B1.** In the left menu, select **Discover → Applications** → **Add applications** → **Create new application**.

**B2. Basics:**

| Field | Value |
|---|---|
| Name | **`GrandAzureHotel`** |
| Description | `Grand Azure Hotel booking system – web, WCF service, SQL, loyalty (Java + PostgreSQL), file share` |
| Type | **Custom** |

**B3. Link workloads.** Select **Link workloads**, then select all six servers: hotel-web, hotel-svc, hotel-sql, hotel-java, hotel-pg, hotel-files.
- If the list lets you expand a server, also tick its workloads: the SQL instance and `HotelDb`, the IIS and Tomcat web apps, and the PostgreSQL instance.
- **Don't** link the appliance (`azmigrate-appliance`).

**B4. Properties:**

| Field | Value | Why |
|---|---|---|
| Business criticality | **High** | Revenue system (bookings) |
| Complexity | **Medium** | 3 tiers, 2 databases, a WCF service |
| Publisher | `Contoso Hospitality` (anything) | Optional |
| Technology stack | `.NET Framework 4.8, WCF, SQL Server 2016, Java 8 / Tomcat, PostgreSQL 14` | Optional |

**B5. Tags** (optional, used for filtering later): `env = onprem-lab`, `app = grandazurehotel`.

**B6.** Select **Review + create** → **Create**. The application now appears under **Discover → Applications**, managed by **User**.

> **Alternative: let Catalyst do it.** **Add applications → Auto discover applications** groups servers by naming pattern, environment and roles. It runs once, takes up to 1 hour, and labels results **Managed by: System** with a confidence score. It's good to demo, but the manual app is quicker and predictable.

### C. Create one assessment for the whole hotel (Plan → Assessments)

> The **only** way in is **Plan → Assessments → Create assessment**. Discover → Applications has no *Create assessment* button. The wizard has four tabs: **Basics → General → Advanced → Review + Create assessment**.

#### C1. Basics tab

1. In the left menu, select **Plan → Assessments** → **+ Create assessment**.
2. **Assessment name:** `asmtgrandazurehotel`
3. Under **Applications and workloads**, select **+ Add applications**. Tick **GrandAzureHotel** and select **Add**.
   - This pulls in everything you linked to the application in step B: the 6 servers, plus SQL, web apps and PostgreSQL if they were discovered.
   - *Alternative:* **+ Add workloads** lets you pick servers, databases and web apps one by one. Use it for a single-workload assessment, for example only PostgreSQL in [11](11-postgres-assessment.md).
4. Check that the list now shows **GrandAzureHotel**, then select **Next**.

#### C2. General tab

Set each field top to bottom, in the same order as the portal:

**Target and pricing**

| Field | Set it to | Why |
|---|---|---|
| Default target location | **Central US** (your lab region) | Prices and SKU availability come from this region |
| Default environment | **Production** | *Dev/Test* shows cheaper dev/test pricing |
| Migration preference | **Modernize (AI-ready)** | Recommends PaaS targets: App Service, SQL MI, AKS/Container Apps, PostgreSQL flexible server. This is the modernization + AI story. **Migrate** = lift-and-shift to Azure VMs. |
| Currency | **US Dollar ($)** | |
| Program/offer | **Pay-As-You-Go** | |
| Default savings option | **3 years reserved as applicable** (default) | Shows the best price. Pick **None** to compare raw pay-as-you-go. |
| Discount (%) | *(greyed out: leave)* | Only editable for some offers |
| Subscription / Uptime | *(greyed out "Not applicable": leave)* | Not used for this offer and environment |

**Landing Zones**

| Field | Set it to | Why |
|---|---|---|
| Include Platform Landing Zone recommendations and cost in TCO | ☐ **Unticked** (default) | Keeps the cost about the hotel app. Tick it to also show hub network, firewall and similar platform costs. |
| Include application architecture and application landing zone recommendations | ☑ **Ticked** (default) | Gives a target architecture for the hotel, which you use later in **Plan → Application design** |

**Assessment criteria**

| Field | Set it to | Why |
|---|---|---|
| Sizing criteria | **Performance-based** | Right-sizes from real CPU, memory and disk use. Choose **As on-premises** if discovery started less than a few hours ago. |
| Performance history | **1 Day** | The lab has about a day of data |
| Percentile utilization | **95th** | Ignores short spikes |
| Comfort factor | **1** (default) | Good for the lab. Use **1.3** to add 30 % headroom, as you would for a real customer. |

**Azure hybrid benefit**

| Field | Set it to | Why |
|---|---|---|
| I have a Windows Server license | ☐ **Untick** for honest pricing | The guests run evaluation licences. Leave it ticked only to demo the "up to 85 % savings" story for a customer with Software Assurance. |
| I have Enterprise Linux subscriptions | ☐ **Untick** | Covers RHEL and SLES only. The lab's Linux guests are Ubuntu, so it doesn't apply. |

**Security**

| Field | Set it to | Why |
|---|---|---|
| Include Microsoft Defender for cloud? | ☑ **Ticked** (default) | Adds security cost and value to the TCO |

Select **Next**.

#### C3. Advanced tab

The portal says *"You can proceed with assessment without customizing advanced settings"*. **For the lab, leave everything at the defaults and select Next.** You can change these later and **recalculate** the assessment.

What each **Edit defaults** link controls, in case you want to show it:

| Section | Row | What you can change |
|---|---|---|
| Infrastructure settings | Server (Machine) | VM series, storage type, security (e.g. Trusted Launch) |
| Infrastructure settings | File shares | Azure Files tier and redundancy |
| Database settings | SQL Server | Target type (leave **Recommended** so it compares SQL MI, SQL Database and SQL Server on Azure VM), service tier |
| Database settings | PostgreSQL | Flexible server tier: **General Purpose**, or **Burstable** for dev/test |
| Web app settings | Web application (Java/ASP.Net) | App Service plan / container targets |
| Application settings | Application | Settings for application-level recommendations |

#### C4. Review + Create assessment

1. Check the summary: name `asmtgrandazurehotel`, application GrandAzureHotel, Central US, **Modernize (AI-ready)**, Performance-based / 1 Day / 95th.
2. Select **Create assessment**. It takes about 5–15 minutes.
3. Open it: **Plan → Assessments** → `asmtgrandazurehotel`. Use **Refresh** if it still shows *Computing*.

### D. Read the assessment

The report shows several **migration paths**, for example **PaaS preferred** and **Lift and shift**. For each workload it shows a recommended target, alternative targets, readiness, right-sized SKU and monthly cost. What to expect for the lab:

| Workload | Expected recommendation | Follow-up doc |
|---|---|---|
| 6 servers | Azure VM: **Ready** (Gen2, Secure Boot off, supported OS). WS2016 flagged for end of support. | [06](06-lift-and-shift.md) |
| `HotelDb` on SQL 2016 | **Azure SQL Managed Instance** Ready (chosen path). Alternatives: SQL Database (incl. Hyperscale) and SQL Server on Azure VM. | [07](07-sql-to-sqlmi.md) |
| hotel-web (ASP.NET) | **App Service** Ready, possibly with warnings | [08](08-dotnet-to-appservice-copilot.md) |
| hotel-svc (WCF) | App Service with **issues** (WCF bindings), or **AKS** (containers) | [09](09-wcf-to-aks.md) |
| loyalty (Tomcat / Java 8) | App Service (Java), AKS, or **Container Apps** where offered | [10](10-java-to-aca.md) |
| PostgreSQL 14 (preview) | **Azure Database for PostgreSQL flexible server** | [11](11-postgres-assessment.md) |
| hotel-files | Azure VM, or a file-share recommendation if shares were discovered | [12](12-files-to-azure-files.md) |

Talking point: blockers such as WCF bindings or Java 8 are exactly what **GitHub Copilot app modernization** fixes in [08](08-dotnet-to-appservice-copilot.md)–[10](10-java-to-aca.md).

📸 *Screenshot placeholder: assessment overview with PaaS preferred vs Lift and shift.*

### E. Build the business case (Decide → Business case)

**E1.** In the left menu, select **Decide → Business case** → **Create business case**. Or, on the project **Overview**, use the Business case card → **Build business case**.

**E2. Name:** `bcgrandazurehotel`.

**E3. Configuration.** The easiest option is **Use configuration from an existing assessment** → `asmtgrandazurehotel` → jump to **E6**.

Or choose **Define configuration** and set:

**E4. Basics tab** → Scope **Select workloads or applications** → **GrandAzureHotel**. Use **Entire data center** to include everything discovered.

**E5. General tab:**

| Setting | Value |
|---|---|
| Default target location | Lab region |
| Default environment | Production |
| **Migration preference** | **Modernize (AI-ready)**, same as the assessment. This makes the *PaaS preferred* path the recommended one. Choose **Migrate** to recommend lift-and-shift to Azure VMs instead. |
| Currency / Program/offer / Savings | Same as the assessment |
| Landing zones | Optional: include landing-zone cost |
| Azure hybrid benefit | Same as the assessment: **untick** both boxes (eval licences, Ubuntu) |
| Include Microsoft Defender for Cloud | Yes, to show security cost and value |

Leave **Advanced** at the defaults → **Save**.

**E6.** Select **Create business case** and wait a few minutes.

**E7. Review:**
- On-premises vs Azure **TCO** and year-on-year cash flow
- **Azure Value Uplift** and **Total Economic Benefit**
- **Discovery insights**: OS and DB **support status**. Point out WS2016 and SQL 2016 here.
- **Quick wins**
- Each migration path side by side

You can switch the selected path later. To adjust rates, go to **Manage → Cost assumptions**.

**E8.** Export or download the business case (if offered) for the customer conversation.

📸 *Screenshot placeholder: business case overview – TCO comparison and "out of support" insights.*

### F. Optional: other Decide pages

These pages are new in Catalyst, so explore them live. Labels and preview status may change.

| Page | What to show |
|---|---|
| **Decide → Software recommendations** | Recommendations for the discovered software inventory (e.g. SQL 2016, Tomcat, .NET Framework) |
| **Decide → Security Insights** | Security posture of the discovered servers (unsupported OS, missing protection) |
| **Decide → Decision briefings** | A summary you can share with decision makers |

## Catalyst agent

> ⚠️ **Status conflict:** public Learn docs describe the **Azure Catalyst agent** (built on Azure Copilot) as **preview**; internal Ignite 2026 briefings describe it as **GA**. Present it as *"preview in public docs at time of writing"* unless the portal shows otherwise.

Prerequisites (Learn): permissions on the Catalyst project and **Azure Copilot enabled for the tenant** ([manage access](https://learn.microsoft.com/azure/copilot/manage-access)). Open Azure Copilot in the portal (or the agent pane in the Catalyst project) and try:

| Prompt | Expect |
|---|---|
| *Summarize the servers discovered in project migr-mhcat and their OS support status.* | 6 servers, WS2016 near EOS, Ubuntu 22.04 |
| *Which SQL Server instances are out of support and what are my target options?* | hotel-sql, SQL 2016, MI / SQL DB / SQL VM |
| *What are the dependencies of hotel-web?* | hotel-sql:1433, hotel-svc:80 |
| *Propose migration waves for the GrandAzureHotel application with dependencies kept together.* | Wave suggestions → [05](05-wave-planning.md) |
| *Estimate monthly Azure cost if I move hotel-web to App Service and hotel-sql to SQL MI.* | Cost range from the assessment |

## Expected result

- One application, `GrandAzureHotel`.
- One assessment that covers VMs, SQL, web apps and PostgreSQL.
- A business case that tells the story: **cost savings + removal of end-of-support risk** for the Grand Azure Hotel.

## Cleanup

Applications, assessments and business cases have no cost.

## Learn

- [Define and manage applications](https://learn.microsoft.com/azure/migrate/define-manage-applications?view=migrate)
- [Create an application assessment](https://learn.microsoft.com/azure/migrate/create-application-assessment?view=migrate)
- [Create an Azure VM assessment](https://learn.microsoft.com/azure/migrate/how-to-create-assessment?view=migrate)
- [Assess PostgreSQL workloads (preview)](https://learn.microsoft.com/azure/migrate/tutorial-assess-postgresql?view=migrate)
- [Build a business case](https://learn.microsoft.com/azure/migrate/how-to-build-a-business-case?view=migrate)
- [SQL Server 2016 lifecycle](https://learn.microsoft.com/lifecycle/products/sql-server-2016) · [Windows Server 2016 lifecycle](https://learn.microsoft.com/lifecycle/products/windows-server-2016)

<!-- journey:footer -->

---

**✅ Done when:** `GrandAzureHotel` has an assessment and a business case that flags the **end-of-support** servers.

| Previous | | Next |
|:---|:---:|---:|
| ⬅️ [03b – Import](03b-discover-import.md) | 🗺️ [Journey](START-HERE.md) | [05 – Wave planning](05-wave-planning.md) ➡️ |
<!-- /journey:footer -->
