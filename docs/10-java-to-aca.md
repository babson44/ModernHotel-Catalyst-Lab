# 10 – Java 8 / Tomcat loyalty app → Azure Container Apps

<!-- journey:header -->
<sub>🗺️ [Journey](START-HERE.md) › [1 Prepare](00-prereqs.md) › [2 Deploy](01-deploy.md) › [3 Discover](02-discover-appliance.md) › [4 Assess](04-assess-business-case.md) › [5 Plan waves](05-wave-planning.md) › **6 Migrate** › [7 Code and AI](13-code-insights-modernize-cli.md)</sub>

| Stage | Needed for | Who | ⏳ Meanwhile you can |
|---|---|---|---|
| **6 Migrate** | 🟢 Deep dive for **Wave 1** · paths B, C (the code part needs no lab) | 👤 You + GitHub Copilot | The Copilot upgrade can start while the lab is still booting |
<!-- /journey:header -->

> **Goal:** use Catalyst's Java/Tomcat assessment of `hotel-java`, then let **GitHub Copilot modernization for Java** upgrade the loyalty app (Java 8 → 21, Spring Boot 2.7 → 3.x, `javax` → `jakarta`), make it passwordless to **Azure Database for PostgreSQL flexible server**, and run it on **Azure Container Apps**.
> **Time:** 60–90 min.
> **Product:** Azure Catalyst (formerly Azure Migrate) + GitHub Copilot modernization.

## Feature status

| Capability | Status |
|---|---|
| Java/Tomcat web app discovery + assessment | GA |
| Assessment target Azure Container Apps | **Preview** |
| GitHub Copilot modernization for Java (upgrade + migration tasks) | GA |
| Container Apps, PostgreSQL flexible server Entra auth | GA |

## Lab values

| Item | Value |
|---|---|
| Source | `hotel-java` 192.168.10.14, Ubuntu 22.04, Tomcat 9, OpenJDK 8 |
| App | `loyalty.war`, Spring Boot 2.7, `http://hotel-java.modernhotel.lab:8080/loyalty/` |
| Config | `/etc/loyalty/application.properties` (`spring.datasource.*`, user `loyalty_app`) |
| API | `GET /loyalty/api/members`, `GET /loyalty/api/members/{email}`, `POST /loyalty/api/members/{email}/points`, health `/loyalty/actuator/health` |
| Source code | `app/legacy-java` |
| Target subnet | `snet-aca` 10.20.4.0/23 (delegated `Microsoft.App/environments`) |

## Steps

### A. Catalyst assessment

**Plan → Assessments** → `asmtgrandazurehotel` → `loyalty` (Tomcat on hotel-java; also under **Discover → Web apps**) → check target **Azure Container Apps** (preview) and compare with App Service / AKS. Note findings: Java 8 EOL runtime, external config file, DB credentials in a file.

### B. Upgrade with Copilot

1. Open `app/legacy-java` in VS Code (with *GitHub Copilot modernization* + Java extensions, JDK 21, Maven) → branch `modernize/loyalty`.
2. Copilot modernization → **Assess** → review the report (Java version, Spring Boot 2.7 EOL, `javax.*`, WAR packaging, password in config).
3. Run the **upgrade**: *"Upgrade this project to Java 21 and Spring Boot 3.x"* – the agent updates `pom.xml`, migrates `javax.*` → `jakarta.*`, fixes deprecated APIs, builds and runs tests in a loop.
4. Apply migration task *passwordless PostgreSQL with managed identity* (predefined task – verify name) or prompt:
   ```text
   Use spring-cloud-azure-starter-jdbc-postgresql with passwordless (Entra ID) auth to Azure Database for
   PostgreSQL flexible server; read config from environment variables; package as an executable JAR on
   port 8080 keeping context path /loyalty. Follow .github/modernize/rulebook/agent-rulebook.md and the
   hotel-managed-identity skill.
   ```
5. `mvn clean package` → `java -jar target/*.jar` → `/loyalty/actuator/health` = `UP`.

### C. Target database

Deploy PostgreSQL flexible server and migrate the `loyalty` DB – see [11](11-postgres-assessment.md). Create an Entra principal for the app:

```sql
-- connected to the flexible server as the Entra admin, database postgres
SELECT * FROM pgaadauth_create_principal('<aca-identity-name>', false, false);
-- then in database loyalty: GRANT the needed privileges to "<aca-identity-name>"
```

### D. Deploy to Container Apps

```bash
az deployment group create -g <rg> -f targets/aca.bicep -p namePrefix=<prefix>   # see targets/README.md
az containerapp up -n loyalty -g <rg> --environment <aca-env-name> \
  --source . --ingress external --target-port 8080
az containerapp identity assign -n loyalty -g <rg> --user-assigned <identity-id>   # if not set by bicep
az containerapp update -n loyalty -g <rg> --set-env-vars \
  SPRING_DATASOURCE_URL="jdbc:postgresql://<pg-name>.postgres.database.azure.com:5432/loyalty?sslmode=require" \
  SPRING_DATASOURCE_USERNAME="<aca-identity-name>" \
  SPRING_DATASOURCE_AZURE_PASSWORDLESSENABLED=true \
  AZURE_CLIENT_ID="<identity-client-id>"
```

Verify: `https://<fqdn>/loyalty/api/members` returns the 15 members (same emails as hotel guests).

📸 *Screenshot placeholder: Container App overview (Running) and JSON list of loyalty members.*

## Shortcut (no code changes)

> **This is lift-and-containerize, not modernization.** The shortcut runs the **unchanged** Java 8 `loyalty.war` on Tomcat 9 in a container and signs in to PostgreSQL with a password. The real modernization is steps A–D above: Java 21, Spring Boot 3 and passwordless (Entra) sign-in. Use the shortcut to see the app on Container Apps quickly or when time is short.

**Before you start**

- Wave 1 targets exist: `./scripts/Deploy-WaveTargets.ps1 -ResourceGroup <rg> -Wave 1` (ACR, Container Apps environment, PostgreSQL flexible server, migration Key Vault).
- PostgreSQL **password sign-in is on**. Wave 1 does this by default and stores the admin password as secret `pg-admin-password` in the migration Key Vault (`kv<prefix>mig...`). If you deployed `targets/postgres-flex.bicep` yourself in Entra-only mode, redeploy it with `enablePasswordAuth=true` and store the password in that secret.
- Azure CLI signed in (`az login`) and Owner (or User Access Administrator) on the resource group, so the script can grant roles.

```powershell
.\scripts\Deploy-ModernApps.ps1 -ResourceGroup <rg> -App loyalty
```

What the script does (safe to re-run):

1. Builds the image `loyalty-legacy` in ACR from [app/legacy-java/Dockerfile.aca](../app/legacy-java/Dockerfile.aca): Maven builds the unchanged source, then the WAR runs on `tomcat:9.0-jdk8-temurin`. No Docker needed on your machine.
2. Gives the environment's identity `id-<prefix>-loyalty` **AcrPull** and **Key Vault Secrets User**.
3. Creates (or updates) the Container App **`loyalty-legacy`** with external HTTPS ingress. The password is a **Key Vault reference**: Container Apps reads it with the managed identity, and the script never sees it.
4. Points Spring at `jdbc:postgresql://<pg-name>.postgres.database.azure.com:5432/loyalty?sslmode=require`. On start-up the app creates its tables and the 15 sample members if they are missing (the SQL script only creates what is missing, so data you migrated in [11](11-postgres-assessment.md) is kept).
5. Waits for `/loyalty/actuator/health` and prints the URL.

Verify: `https://<fqdn>/loyalty/api/members` returns the 15 members. The Copilot path in step D deploys a separate app named `loyalty`, so you can compare both side by side.

If the app logs `permission denied for schema public`, run as the PostgreSQL Entra admin, in database `loyalty`: `GRANT ALL ON SCHEMA public TO pgadmin;`

**What it proves:** the legacy app runs unchanged on Container Apps against Azure Database for PostgreSQL, with images from ACR and the password kept in Key Vault.

**What it skips:** the Java 21 / Spring Boot 3 upgrade, passwordless database sign-in and the Copilot assessment. It stays on Java 8, which is out of mainstream support – treat it as a stepping stone.

## Cleanup / cost

Container Apps scale to zero on the Consumption profile; delete the environment when done.

## Learn

- [GitHub Copilot modernization for Java](https://learn.microsoft.com/azure/developer/java/migration/migrate-github-copilot-app-modernization-for-java)
- [Passwordless connection to PostgreSQL from Spring](https://learn.microsoft.com/azure/developer/java/spring-framework/configure-spring-data-jdbc-with-azure-postgresql)
- [Deploy to Container Apps with `az containerapp up`](https://learn.microsoft.com/azure/container-apps/containerapp-up)

<!-- journey:footer -->

---

**✅ Done when:** the loyalty app runs on Container Apps against the PostgreSQL flexible server.

| Previous | | Next |
|:---|:---:|---:|
| ↩️ [Back to Wave 1](05b-execute-waves.md#wave-1) | 🗺️ [Journey](START-HERE.md) | [11 – PostgreSQL (Wave 1)](11-postgres-assessment.md) ➡️ |
<!-- /journey:footer -->
