---
name: hotel-managed-identity
description: Replace SQL Server and PostgreSQL username/password connection strings in the Grand Azure Hotel apps with Microsoft Entra ID authentication using managed identity (Azure SQL Managed Instance for HotelDb, Azure Database for PostgreSQL Flexible Server for the loyalty DB). Use when a plan migrates hotel-web, hotel-svc, ModernHotel.API or the loyalty service to Azure, or when rulebook policies P-01, P-02 or P-03 (no passwords, Key Vault, no Windows auth) apply.
---

# Hotel managed identity – passwordless database access

Rulebook policies **P-01** (managed identity, no passwords in connection strings), **P-02** (remaining secrets in
Key Vault) and **P-03** (no Windows-auth dependency) apply to every Grand Azure Hotel app.

Today the apps use passwords:

| App | Where | Current setting |
|---|---|---|
| hotel-web, hotel-svc | `app/legacy-dotnet/src/HotelLegacy.Web/Web.config`, `app/legacy-dotnet/src/HotelLegacy.Services/Web.config` | `HotelDb` = `User ID=hotel_app;Password=__HOTEL_SQL_APP_PASSWORD__` (`System.Data.SqlClient`) |
| ModernHotel.API | `app/modern/src/ModernHotel.API/appsettings*.json` | `ConnectionStrings:HotelDb` (`Trusted_Connection=True` locally) |
| loyalty | `app/legacy-java/src/main/resources/application.properties` + `/etc/loyalty/application.properties` | `spring.datasource.username=loyalty_app`, `spring.datasource.password=...` |

The target: each app runs with a **user-assigned managed identity** (one per app: `id-hotel-web`, `id-hotel-svc`,
`id-loyalty`), the database trusts that identity, and no password exists anywhere – not in config, not in
Key Vault, not in pipeline variables. Locally, developers authenticate with their own Entra ID account
(`az login` / Visual Studio / IntelliJ) through `DefaultAzureCredential`.

## Part 1 – Azure SQL Managed Instance (HotelDb) from .NET

### 1. Infrastructure
- Set a **Microsoft Entra admin** on the managed instance (an Entra group such as `sg-hotel-sql-admins`), and
  enable **Microsoft Entra-only authentication** once all apps are migrated.
- Create the user-assigned managed identity and attach it to the App Service / AKS workload (AKS: workload
  identity with a federated credential for the service account) / Container App.
- Give the managed instance permission to read Entra ID (Directory Readers role on the instance identity, or
  the Microsoft Graph permissions) so `FROM EXTERNAL PROVIDER` works.

### 2. Database user (run as the Entra admin)
```sql
USE HotelDb;
CREATE USER [id-hotel-web] FROM EXTERNAL PROVIDER;
ALTER ROLE db_datareader ADD MEMBER [id-hotel-web];
ALTER ROLE db_datawriter ADD MEMBER [id-hotel-web];

CREATE USER [id-hotel-svc] FROM EXTERNAL PROVIDER;
ALTER ROLE db_datareader ADD MEMBER [id-hotel-svc];
ALTER ROLE db_datawriter ADD MEMBER [id-hotel-svc];
-- grant EXECUTE on stored procedures if the app uses them
GRANT EXECUTE TO [id-hotel-svc];
```
Grant only what the app needs; `db_owner` is not allowed. Use a separate identity for EF Core migrations
(pipeline identity) instead of giving the app DDL rights.

### 3. Code and configuration
1. Replace `System.Data.SqlClient` with **`Microsoft.Data.SqlClient`** (EF Core's `Microsoft.EntityFrameworkCore.SqlServer`
   already uses it).
2. Connection string – no `User ID`/`Password`, no `Integrated Security`/`Trusted_Connection`:
   ```text
   Server=tcp:<mi-name>.<dns-zone>.database.windows.net,1433;Database=HotelDb;Authentication=Active Directory Default;Encrypt=True;
   ```
   For a user-assigned identity add `User Id=<client-id-of-id-hotel-web>` (this is the identity's client ID,
   not a password), or set the environment variable `AZURE_CLIENT_ID` and use `Authentication=Active Directory Managed Identity`.
3. App Service: put the connection string in the **Connection strings** settings (type `SQLAzure`) from Bicep;
   AKS / Container Apps: environment variable `ConnectionStrings__HotelDb`. Remove it from `Web.config` /
   `appsettings.json` except a local-dev value with `Authentication=Active Directory Default`.
4. Keep `EnableRetryOnFailure()` (EF Core) – token acquisition and failover can cause transient errors.
5. Delete the `__HOTEL_SQL_APP_PASSWORD__` placeholder and its replacement step from deployment scripts for Azure
   targets, and delete the Key Vault secret `hotel-sql-app-password` after cut-over.

## Part 2 – Azure Database for PostgreSQL Flexible Server (loyalty DB) from Spring Boot

### 1. Infrastructure
- Enable **Microsoft Entra authentication** on the flexible server (Entra + PostgreSQL authentication during
  migration, Entra-only afterward) and set an Entra admin.
- Create the user-assigned managed identity `id-loyalty` and assign it to the Container App.

### 2. Database role (connect as the Entra admin to the `postgres` database)
```sql
SELECT * FROM pgaadauth_create_principal('id-loyalty', false, false);
```
Then, connected to the `loyalty` database:
```sql
GRANT CONNECT ON DATABASE loyalty TO "id-loyalty";
GRANT USAGE ON SCHEMA public TO "id-loyalty";
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO "id-loyalty";
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO "id-loyalty";
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO "id-loyalty";
```
The role name must equal the managed identity's display name.

### 3. Code and configuration (Spring Boot 3 / Java 21)
1. Add the Spring Cloud Azure BOM and the passwordless JDBC starter to `pom.xml`:
   ```xml
   <dependencyManagement>
     <dependencies>
       <dependency>
         <groupId>com.azure.spring</groupId>
         <artifactId>spring-cloud-azure-dependencies</artifactId>
         <version>${spring-cloud-azure.version}</version>
         <type>pom</type>
         <scope>import</scope>
       </dependency>
     </dependencies>
   </dependencyManagement>

   <dependency>
     <groupId>com.azure.spring</groupId>
     <artifactId>spring-cloud-azure-starter-jdbc-postgresql</artifactId>
   </dependency>
   ```
   Use the Spring Cloud Azure 5.x line that matches the Spring Boot 3 version.
2. `application.properties` (or Container App environment variables):
   ```properties
   spring.datasource.url=jdbc:postgresql://<server>.postgres.database.azure.com:5432/loyalty?sslmode=require
   spring.datasource.username=id-loyalty
   spring.datasource.azure.passwordless-enabled=true
   spring.cloud.azure.credential.managed-identity-enabled=true
   spring.cloud.azure.credential.client-id=${AZURE_CLIENT_ID}
   ```
   Remove `spring.datasource.password` completely. Keep `spring.jpa.hibernate.ddl-auto=none`/`validate`.
3. Locally, `DefaultAzureCredential` uses the developer's `az login`; the developer's Entra account needs its
   own PostgreSQL role (`pgaadauth_create_principal('<upn>', false, false)`), or use the H2 profile.
4. Delete the `/etc/loyalty/application.properties` password and the Key Vault secret `loyalty-pg-app-password`
   after cut-over.

## Part 3 – Other secrets (Key Vault)

- Anything that still needs a secret (third-party API keys, OTA partner certificates) goes into **Azure Key Vault**
  (RBAC). Grant the app identity **Key Vault Secrets User** on that vault only.
- App Service: Key Vault references `@Microsoft.KeyVault(SecretUri=...)`. Container Apps: secrets with
  `keyVaultUrl` + identity. AKS: Secrets Store CSI driver with workload identity.
- Storage (Azure Files, blobs) and Service Bus: RBAC roles for the identity – never account keys or SAS in config.

## Verification checks

1. `grep -RinE "password=|pwd=|User ID=.*;Password|Trusted_Connection|Integrated Security|AccountKey=" app/` returns
   no production configuration (local-dev H2 or emulator settings are allowed and must be marked as such).
2. The app starts in Azure and `/health` (hotel apps) or `/actuator/health` (loyalty) reports the database
   component **UP**.
3. Azure SQL MI: `SELECT name, type_desc, authentication_type_desc FROM sys.database_principals WHERE name LIKE 'id-%';`
   shows `EXTERNAL_USER` / `EXTERNAL`.
4. PostgreSQL: `SELECT * FROM pgaadauth_list_principals(false);` lists `id-loyalty`.
5. Rotating or deleting the old SQL login `hotel_app` / PostgreSQL role `loyalty_app` doesn't break the apps;
   then drop them.
6. Rulebook compliance report (`.github/modernize/modernization-plan/rulebook-compliance.md`) shows P-01–P-03 as met.
