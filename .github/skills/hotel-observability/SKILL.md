---
name: hotel-observability
description: Add OpenTelemetry tracing, metrics and logs exported to Azure Monitor Application Insights to the Grand Azure Hotel .NET apps (hotel-web, hotel-svc, ModernHotel.API/Web) and the Java loyalty service. Use when modernizing or containerizing a hotel app, when a plan targets App Service, AKS or Azure Container Apps, or when rulebook policy P-12 (OpenTelemetry + Azure Monitor) applies.
---

# Hotel observability – OpenTelemetry + Azure Monitor

Rulebook policy **P-12** requires every Grand Azure Hotel application to send traces, metrics and logs with
OpenTelemetry to Azure Monitor (workspace-based Application Insights). **P-13** forbids personal data in logs.
Apply the steps for the application's stack, then run the verification checks.

## General rules

- The Application Insights **connection string** is configuration, not a secret, but it **MUST NOT** be
  hard-coded. Read it from the environment variable `APPLICATIONINSIGHTS_CONNECTION_STRING` (set by Bicep
  on App Service / Container Apps / AKS deployment). Use Microsoft Entra ID authentication for ingestion
  where the platform supports it (managed identity with the *Monitoring Metrics Publisher* role).
- Set the service name so the Application Map shows readable nodes:
  - `hotel-web`, `hotel-svc`, `loyalty` (env var `OTEL_SERVICE_NAME`, or `OTEL_RESOURCE_ATTRIBUTES=service.name=...,service.namespace=grand-azure-hotel`).
- Keep the existing health endpoints (`/health`, `/actuator/health`) out of request telemetry sampling noise
  only if they flood the data; never remove them.
- Do not log guest names, emails, phone numbers or card data. Log IDs instead (reservation ID, member ID).

## .NET (ASP.NET Core, .NET 10)

Applies to `app/modern/src/ModernHotel.API`, `app/modern/src/ModernHotel.Web` and to `app/legacy-dotnet`
projects **after** they are upgraded to ASP.NET Core / CoreWCF.

1. Add the Azure Monitor OpenTelemetry distro package to the web/API project:
   ```bash
   dotnet add package Azure.Monitor.OpenTelemetry.AspNetCore
   ```
2. Register it in `Program.cs`, right after `WebApplication.CreateBuilder(args)`:
   ```csharp
   using Azure.Monitor.OpenTelemetry.AspNetCore;

   builder.Services.AddOpenTelemetry().UseAzureMonitor();
   ```
   The distro reads `APPLICATIONINSIGHTS_CONNECTION_STRING` and collects ASP.NET Core requests,
   `HttpClient` calls, SQL client dependencies, `ILogger` logs and runtime metrics.
3. Set the service name (either env var `OTEL_SERVICE_NAME=hotel-web` / `hotel-svc`, or in code):
   ```csharp
   using OpenTelemetry.Resources;

   builder.Services.AddOpenTelemetry()
       .UseAzureMonitor()
       .ConfigureResource(r => r.AddService(serviceName: "hotel-web", serviceNamespace: "grand-azure-hotel"));
   ```
4. Optional custom telemetry for business events (bookings, cancellations):
   ```csharp
   using System.Diagnostics;
   using System.Diagnostics.Metrics;

   static readonly ActivitySource Source = new("GrandAzureHotel.Reservations");
   static readonly Meter Meter = new("GrandAzureHotel.Reservations");
   static readonly Counter<long> Bookings = Meter.CreateCounter<long>("hotel.reservations.created");
   ```
   Register them: `.WithTracing(t => t.AddSource("GrandAzureHotel.Reservations")).WithMetrics(m => m.AddMeter("GrandAzureHotel.Reservations"))`.
5. Remove the old telemetry: `Microsoft.ApplicationInsights.*` classic SDK packages, `ApplicationInsights.config`,
   `<TelemetryInitializers>` and custom file loggers (`System.Diagnostics.Trace` to log files on `C:\Logs`).
6. Use structured logging: `logger.LogInformation("Reservation {ReservationId} created", id);` – no string
   concatenation, no guest names.

## Java (Spring Boot loyalty service)

Applies to `app/legacy-java` after the upgrade to Java 21 / Spring Boot 3. The preferred option is the
**Azure Monitor OpenTelemetry Java agent** (Application Insights Java 3.x agent) – no code changes needed.

### Option A – Java agent in the container image (preferred for Azure Container Apps)

1. Download the agent jar `applicationinsights-agent-3.x.x.jar` (latest 3.x release from the
   `microsoft/ApplicationInsights-Java` GitHub releases) in the Dockerfile build stage and copy it into the image:
   ```dockerfile
   ARG AI_AGENT_VERSION=3.7.1
   ADD https://github.com/microsoft/ApplicationInsights-Java/releases/download/${AI_AGENT_VERSION}/applicationinsights-agent-${AI_AGENT_VERSION}.jar /opt/ai/applicationinsights-agent.jar
   ```
   Make the file readable by the non-root runtime user (policy P-07).
2. Start the JVM with the agent:
   ```dockerfile
   ENV JAVA_TOOL_OPTIONS="-javaagent:/opt/ai/applicationinsights-agent.jar"
   ```
3. Configure with environment variables on the Container App (Bicep `env` section):
   - `APPLICATIONINSIGHTS_CONNECTION_STRING` – from the Application Insights resource.
   - `OTEL_SERVICE_NAME=loyalty` (or `APPLICATIONINSIGHTS_ROLE_NAME=loyalty`).
   - Optional `applicationinsights.json` next to the jar for sampling (`"sampling": { "percentage": 100 }` in the lab).
4. The agent automatically captures Spring MVC requests, JDBC (PostgreSQL) calls, `RestTemplate`/`RestClient`
   calls to hotel-svc, Logback logs and JVM metrics.

### Option B – lab VM (Tomcat 9, before containerization)

Add to `/usr/share/tomcat9/bin/setenv.sh` (or `/etc/default/tomcat9`):
```bash
JAVA_OPTS="$JAVA_OPTS -javaagent:/opt/ai/applicationinsights-agent.jar"
export APPLICATIONINSIGHTS_CONNECTION_STRING="<from Key Vault / deployment>"
export APPLICATIONINSIGHTS_ROLE_NAME="loyalty"
```

### Custom spans and metrics (optional)

Add `io.opentelemetry:opentelemetry-api` (version managed by the agent) and use
`@io.opentelemetry.instrumentation.annotations.WithSpan` on `LoyaltyService.addPoints` / `redeem`, or a
`Meter` counter `loyalty.points.awarded`.

Remove legacy logging smells: `System.out.println`, log files under `/var/log/loyalty` that nobody ships,
and logging of member emails.

## Infrastructure (Bicep)

- One **Log Analytics workspace** and one workspace-based **Application Insights** resource per environment.
- Pass the connection string to apps as `APPLICATIONINSIGHTS_CONNECTION_STRING` (App Service app setting,
  Container Apps env var, AKS deployment env / ConfigMap).
- Tag the resources (policy P-14).

## Verification checks

1. Build passes (`dotnet build` / `mvn -B verify`) and existing tests pass.
2. Run the app with `APPLICATIONINSIGHTS_CONNECTION_STRING` set and call a few endpoints
   (`/`, `/api/rooms`, `/loyalty/api/members`).
3. In Application Insights within ~5 minutes:
   - **Live Metrics** shows the instance.
   - **Application Map** shows `hotel-web → hotel-svc → SQL` and `loyalty → hotel-svc`, `loyalty → PostgreSQL`.
   - **Transaction search** has requests, dependencies and traces with the same operation ID.
   - KQL: `requests | where cloud_RoleName in ("hotel-web","hotel-svc","loyalty") | summarize count() by cloud_RoleName`.
4. `grep` the code: no hard-coded `InstrumentationKey=` / connection strings, no guest emails in log statements.
