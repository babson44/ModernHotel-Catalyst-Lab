# Grand Azure Hotel – Loyalty (legacy Java)

The loyalty program for the **Grand Azure Hotel**. It is **intentionally legacy** so that
GitHub Copilot modernization has real work to do when you upgrade it and move it to
**Azure Container Apps** (see [docs/10-java-to-aca.md](../../docs/10-java-to-aca.md)).

| | Today (lab "on-prem") | Target |
|---|---|---|
| Runtime | Java 8 (OpenJDK 8) | Java 21 LTS |
| Framework | Spring Boot 2.7.18 (`javax.*`) | Spring Boot 3.x (`jakarta.*`) |
| Packaging | `loyalty.war` on external Tomcat 9 | Executable JAR in a container image |
| Host | `hotel-java` (Ubuntu 22.04, 192.168.10.14) | Azure Container Apps |
| Database | PostgreSQL 14 on `hotel-pg`, password auth | Azure Database for PostgreSQL – Flexible Server, Entra ID / managed identity |
| Config | `/etc/loyalty/application.properties` | Container Apps env vars + Key Vault references |

## What it does

- `GET /loyalty/` – Thymeleaf page (Bootstrap 3) listing members, tiers and rewards, plus the status of the WCF reservation service.
- `GET /loyalty/api/members` – all members.
- `GET /loyalty/api/members/{email}` – one member.
- `POST /loyalty/api/members/{email}/points` – body `{"points": 1200, "reason": "Stay - 2 nights"}`; adds points and recalculates the tier.
- `GET /loyalty/api/rewards` – reward catalog.
- `POST /loyalty/api/members/{email}/redeem/{rewardCode}` – redeem a reward (409 if the balance is too low).
- `GET /loyalty/actuator/health` → `{"status":"UP"}`, `GET /loyalty/actuator/info`.

Tiers (by points balance): `BRONZE` < 5,000 ≤ `SILVER` < 15,000 ≤ `GOLD` < 40,000 ≤ `PLATINUM`.
The 15 members are the same guests (same e-mail addresses) as the hotel database `HotelDb`.

## Legacy characteristics (on purpose – leave them for Copilot)

| Smell | Where | Expected modernization |
|---|---|---|
| Java 8, Spring Boot 2.7 (end of OSS support) | `pom.xml` | Java 21, Spring Boot 3.x |
| `javax.persistence`, `javax.validation`, `javax.servlet` | entities, `PointsRequest`, `RequestLoggingFilter` | `jakarta.*` |
| WAR + `SpringBootServletInitializer`, `spring-boot-starter-tomcat` *provided* | `LoyaltyApplication`, `pom.xml` | Executable JAR, embedded Tomcat, container image |
| Field injection (`@Autowired` on fields) | services/controllers | Constructor injection |
| `java.util.Date` + `@Temporal` | `Member`, `PointsTransaction` | `java.time.Instant` / `LocalDateTime` |
| Hand-built `RestTemplate` to a plain-HTTP WCF endpoint, catch-all `try/catch` | `ReservationsClient` | `RestClient`/`WebClient`, resilience, HTTPS, service discovery |
| Username/password to PostgreSQL in a file on disk | `/etc/loyalty/application.properties` | Managed identity (passwordless) + Key Vault |
| No telemetry | – | OpenTelemetry / Azure Monitor (see `.github/skills/hotel-observability`) |
| Bootstrap 3 from a public CDN | `templates/index.html` | Optional UI refresh |

There is deliberately **no Spring Security** and no `WebSecurityConfigurerAdapter`.

## Build and run locally

Requirements: JDK 8 and Maven 3.6+ (CI uses `actions/setup-java` Temurin 8; there is no Maven wrapper).

```bash
mvn -f app/legacy-java/pom.xml verify          # build + tests -> target/loyalty.war
mvn -f app/legacy-java/pom.xml spring-boot:run # http://localhost:8080/loyalty/
```

Locally (and in tests) the app uses an **in-memory H2** database in PostgreSQL mode, created from
`src/main/resources/schema-h2.sql` and `data-h2.sql` (`spring.sql.init.mode=embedded`,
`spring.sql.init.platform=h2`). Hibernate never creates or changes the schema (`ddl-auto=none`).

## Database

[`database/loyalty-db-postgres.sql`](database/loyalty-db-postgres.sql) is the source of truth for the
PostgreSQL schema and seed (tables `members`, `points_transactions`, `rewards`; snake_case names that match
the JPA `@Table`/`@Column` mappings). It is idempotent (`CREATE TABLE IF NOT EXISTS`, `ON CONFLICT DO NOTHING`)
and runs as the application role:

```bash
psql -h hotel-pg.modernhotel.lab -U loyalty_app -d loyalty -v ON_ERROR_STOP=1 -f loyalty-db-postgres.sql
```

The CI workflow publishes it as the `loyalty-db-postgres` artifact / release asset `loyalty-db-postgres.sql`.

## Lab deployment (hotel-java)

`scripts/guests/linux/install-hotel-java.sh` (cloud-init on the `hotel-java` guest):

1. Installs OpenJDK 8 and Tomcat 9 (`tomcat9` package).
2. Writes `/etc/loyalty/application.properties` (readable by the `tomcat` user only):

   ```properties
   spring.datasource.url=jdbc:postgresql://hotel-pg.modernhotel.lab:5432/loyalty
   spring.datasource.username=loyalty_app
   spring.datasource.password=<generated, from Key Vault secret loyalty-pg-app-password>
   ```

   The app loads it through `spring.config.import=optional:file:/etc/loyalty/application.properties`;
   imported values override the H2 defaults. Optionally add `spring.jpa.hibernate.ddl-auto=validate` there
   to make Hibernate verify the PostgreSQL schema at startup.
3. Copies `loyalty.war` (release asset) to `/var/lib/tomcat9/webapps/loyalty.war` → context path `/loyalty`.

Check: `curl http://hotel-java.modernhotel.lab:8080/loyalty/actuator/health` → `{"status":"UP"}`.

## Upgrade path with GitHub Copilot

1. **Assess** – in VS Code (GitHub Copilot app modernization for Java) or with the Modernize CLI
   (`modernize assess`), run an assessment of `app/legacy-java`. Expect findings for Java 8, Spring Boot 2.7,
   `javax.*`, WAR packaging, the plain-text DB password and the plain-HTTP dependency.
2. **Upgrade runtime and framework** – ask Copilot to *"upgrade this project to Java 21 and Spring Boot 3"*.
   It updates `pom.xml`, migrates `javax.*` → `jakarta.*`, fixes deprecated APIs, rebuilds and runs the tests
   until they pass, and scans for CVEs.
3. **Apply company rules** – the repository's rulebook ([`.github/modernize`](../../.github/modernize/README.md))
   and custom skills (`.github/skills/hotel-managed-identity`, `.github/skills/hotel-observability`) steer
   Copilot to passwordless PostgreSQL, Key Vault, OpenTelemetry/Azure Monitor, constructor injection and
   `java.time`.
4. **Containerize and deploy** – switch to JAR packaging, add a Dockerfile (non-root user), and deploy to
   Azure Container Apps (`targets/aca.bicep`) with Azure Database for PostgreSQL Flexible Server
   (`targets/postgres-flex.bicep`). Assess the database first with Azure Catalyst (formerly Azure Migrate)
   PostgreSQL assessment ([docs/11-postgres-assessment.md](../../docs/11-postgres-assessment.md)).
