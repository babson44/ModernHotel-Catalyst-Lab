# Grand Azure Hotel Group – Modernization Rulebook

> Input for the GitHub Copilot modernization agent (`modernize` CLI). Generate the rulebook repository with:
>
> ```bash
> modernize rulebook create --file-path ./agent-rulebook.md --push-git-url https://github.com/<org>/modernize-rulebooks
> ```
>
> The CLI turns this document into `charter.md`, `targets.md` and `policies.md` and pushes them to the
> portfolio repository. Every `modernize plan create` run in a repo whose `.github/modernize/config.json`
> (or `MODERNIZE_PORTFOLIO_URL`) points to that repository then checks its plan against these rules.
> See [.github/modernize/README.md](../README.md).

---

## 1. Charter

### Mission
Move the Grand Azure Hotel Group application portfolio out of the Boston DC1 VMware data center to Azure
**before 30 June 2027**, and modernize the guest-facing applications so they are cheaper to run, more
secure and faster to change.

### Goals
1. **Exit the data center:** all production workloads in Azure by 30 June 2027; no VMware renewal.
2. **Cloud-first, PaaS first:** prefer managed platform services (App Service, Azure Container Apps,
   AKS, Azure SQL Managed Instance, Azure Database for PostgreSQL, Azure Files) over IaaS VMs. Rehost
   to Azure VMs only when a PaaS target is blocked (vendor software, hardware dongles, PCI timing), and
   document the reason and an exit date.
3. **Get current:** no application, runtime or OS past end of support after migration.
4. **Secure by default:** identity-based access, no stored passwords, private networking.
5. **Observable:** every application sends logs, metrics and traces to Azure Monitor.

### Cost guardrails
- Use **Azure Hybrid Benefit** for every Windows Server and SQL Server workload.
- Start with the smallest SKU that meets the assessed performance (Azure Catalyst performance-based
  sizing, 95th percentile, comfort factor 1.3); scale out instead of over-sizing.
- Non-production environments use dev/test pricing, scale to zero (Container Apps) or auto-shutdown.
- Production compute with a steady load gets 1- or 3-year reservations / savings plans after 3 months
  of stable usage.
- Every resource group has a budget with alerts at 80 % and 100 %.
- Target: total run cost at least 25 % below the current data center cost in the business case.

### Out of scope
- Re-architecting the vendor Property Management System (PMS) – rehost only.
- Changing business functionality during migration waves.

---

## 2. Targets

| Workload | Current state | Azure target | Notes |
|---|---|---|---|
| **hotel-web** (booking website, ASP.NET) | IIS on Windows Server, .NET Framework | **Azure App Service** (Windows or Linux code) – **App Service Managed Instance** if the app still needs Windows/IIS features (registry, GAC, COM, drive mapping) | Upgrade to .NET 10 with GitHub Copilot app modernization when possible. |
| **hotel-svc** (WCF reservation service) | IIS on Windows Server, WCF | **Azure Kubernetes Service (AKS)** | Port to CoreWCF on .NET 10 in Linux containers; Windows node pool only as an interim step. |
| **loyalty** (Spring Boot WAR) | Tomcat 9, Java 8, on Linux VMs | **Azure Container Apps** | Java 21, Spring Boot 3, executable JAR in a container image. |
| **HotelDb** (SQL Server 2016) | Always On AG on Windows VMs | **Azure SQL Managed Instance** (General Purpose, zone-redundant in prod) | Migrate with the Managed Instance link or Log Replay Service for minimal downtime. |
| **Loyalty DB** (PostgreSQL 14) | RHEL VMs | **Azure Database for PostgreSQL – Flexible Server** | Upgrade to a supported major version (16 or later). |
| **File shares** | Windows file servers | **Azure Files** (SMB, identity-based access with Entra Kerberos / AD DS) | Azure File Sync only as a transition for branch caches. |
| SSRS reports | SQL Server Reporting Services | Power BI paginated reports (SSRS on an Azure VM only as interim) | |
| PMS, key-card system, RabbitMQ | Windows / Linux VMs | Azure VMs (rehost) in the application landing zone | Document exit plan. |
| POS (PCI DSS) | Windows VMs, PCI cluster | Azure VMs in a dedicated PCI landing zone | Separate wave after QSA review. |

### Platform
- **Regions:** East US 2 (primary), Central US (DR).
- **Container registry:** Azure Container Registry; images pulled with managed identity.
- **Infrastructure as code:** Bicep (or Terraform) in the application repo; no portal-only changes.
- **CI/CD:** GitHub Actions with OpenID Connect (workload identity federation) to Azure – no stored
  service principal secrets.

---

## 3. Policies

Policies use **MUST** (blocking) and **SHOULD** (recommended) wording. A modernization plan that breaks a
MUST policy is not compliant.

### Identity and secrets
- **P-01 (MUST)** Applications **MUST** connect to Azure SQL, Azure Database for PostgreSQL, Storage,
  Service Bus, Key Vault and Container Registry with **managed identity / Microsoft Entra ID**. Connection
  strings **MUST NOT** contain passwords, SQL logins or account keys. Use the skill
  **`hotel-managed-identity`**.
- **P-02 (MUST)** Remaining secrets (third-party API keys, certificates) **MUST** be stored in **Azure Key
  Vault** (RBAC model) and read via Key Vault references or the Azure SDK with managed identity. No
  secrets in source code, `appsettings*.json`, `application.properties`, Dockerfiles or pipeline YAML.
- **P-03 (MUST)** Applications **MUST NOT** depend on Windows authentication / Kerberos to the domain
  (`Integrated Security=SSPI`, `Trusted_Connection`, NTLM-protected endpoints). Replace with Entra ID.

### Runtimes and platforms
- **P-04 (MUST)** .NET applications **MUST** target **.NET 10 (LTS)**. .NET Framework is allowed only for
  App Service Managed Instance interim deployments with an upgrade date.
- **P-05 (MUST)** Java applications **MUST** run on **Java 21 (LTS)** and **Spring Boot 3.x** (`jakarta.*`
  namespaces).
- **P-06 (MUST)** No operating system, database engine or runtime past end of support in the target state.

### Containers
- **P-07 (MUST)** Container images **MUST** run as a **non-root** user, use a minimal, supported base image
  (for example Microsoft Build of OpenJDK / `mcr.microsoft.com/dotnet/aspnet` chiseled or distroless) and
  pin the base image version.
- **P-08 (MUST)** Containers **MUST** expose health endpoints and the platform **MUST** use liveness and
  readiness probes (Spring Boot Actuator `/actuator/health`, ASP.NET Core health checks).
- **P-09 (SHOULD)** Configuration comes from environment variables (12-factor); no config files baked into
  images per environment.

### Networking
- **P-10 (MUST)** PaaS data services (Azure SQL MI, PostgreSQL Flexible Server, Storage, Key Vault, ACR)
  **MUST** be reached via **private endpoints** or VNet integration; public network access disabled.
- **P-11 (MUST)** Internet-facing web apps **MUST** sit behind Azure Front Door or Application Gateway with
  WAF; TLS 1.2 or later only.

### Observability
- **P-12 (MUST)** Every application **MUST** send traces, metrics and logs with **OpenTelemetry** to **Azure
  Monitor / Application Insights** (one workspace-based Application Insights resource per environment).
  Use the skill **`hotel-observability`**.
- **P-13 (SHOULD)** Use structured logging with correlation IDs; no personal data (guest names, emails,
  card data) in logs.

### Governance
- **P-14 (MUST)** Every resource **MUST** have the tags `app`, `env` (`dev`/`test`/`prod`), `owner`,
  `costCenter` and `dataClassification`.
- **P-15 (MUST)** Resources **MUST** be deployed with infrastructure as code from the repository.
- **P-16 (MUST)** Cardholder data (POS) **MUST** stay in the PCI landing zone; no non-PCI workload may share
  its subnets.
- **P-17 (SHOULD)** Enable Microsoft Defender for Cloud plans for App Service, containers, SQL and Storage.

### Required skills
Plans for applications in this portfolio **MUST** include these custom skills (in the application repo
under `.github/skills/`):

| Skill | Purpose | Policies |
|---|---|---|
| `hotel-managed-identity` | Replace SQL/PostgreSQL passwords with Microsoft Entra ID / managed identity. | P-01, P-02, P-03 |
| `hotel-observability` | Add OpenTelemetry with Azure Monitor to .NET and Java apps. | P-12, P-13 |
