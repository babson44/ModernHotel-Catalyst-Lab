using System.Text.Json.Serialization;
using Azure.Monitor.OpenTelemetry.AspNetCore;
using Microsoft.AspNetCore.Diagnostics.HealthChecks;
using Microsoft.EntityFrameworkCore;
using ModernHotel.Infrastructure.Data;

const string CorsPolicyName = "HotelApiCors";

var builder = WebApplication.CreateBuilder(args);

// Connection string comes from configuration only (appsettings.*.json, user secrets,
// or the ConnectionStrings__HotelDb environment variable). Azure SQL with Managed
// Identity is supported via "Authentication=Active Directory Default" in the string.
var connectionString = builder.Configuration.GetConnectionString("HotelDb");
if (string.IsNullOrWhiteSpace(connectionString))
{
    throw new InvalidOperationException(
        "Connection string 'HotelDb' is not configured. Set ConnectionStrings:HotelDb " +
        "in configuration or the ConnectionStrings__HotelDb environment variable.");
}

builder.Services.AddDbContext<HotelDbContext>(options =>
    options.UseSqlServer(connectionString, sql => sql.EnableRetryOnFailure()));

builder.Services.AddControllers()
    .AddJsonOptions(o => o.JsonSerializerOptions.Converters.Add(new JsonStringEnumConverter()));

builder.Services.AddEndpointsApiExplorer();
builder.Services.AddSwaggerGen(c =>
{
    c.SwaggerDoc("v1", new() { Title = "Grand Azure Hotel API", Version = "v1",
        Description = "Hotel management API for the Grand Azure Hotel — Azure Migration Demo" });
});

// CORS: only origins listed in Cors:AllowedOrigins are allowed. Empty list = no cross-origin access.
var allowedOrigins = builder.Configuration.GetSection("Cors:AllowedOrigins").Get<string[]>() ?? [];
builder.Services.AddCors(options =>
    options.AddPolicy(CorsPolicyName, policy =>
    {
        if (allowedOrigins.Length > 0)
        {
            policy.WithOrigins(allowedOrigins).AllowAnyHeader().AllowAnyMethod();
        }
    }));

builder.Services.AddHealthChecks()
    .AddDbContextCheck<HotelDbContext>(name: "database", tags: new[] { "ready" });

if (!string.IsNullOrWhiteSpace(Environment.GetEnvironmentVariable("APPLICATIONINSIGHTS_CONNECTION_STRING")))
{
    builder.Services.AddOpenTelemetry().UseAzureMonitor();
}

var app = builder.Build();

if (builder.Configuration.GetValue("Database:MigrateOnStartup", true))
{
    await MigrateDatabaseAsync(app);
}

if (app.Environment.IsDevelopment())
{
    app.UseSwagger();
    app.UseSwaggerUI(c =>
    {
        c.SwaggerEndpoint("/swagger/v1/swagger.json", "Grand Azure Hotel API v1");
        c.RoutePrefix = "swagger";
    });
}

app.UseCors(CorsPolicyName);
app.UseAuthorization();

app.MapHealthChecks("/health", new HealthCheckOptions { Predicate = _ => false });
app.MapHealthChecks("/health/ready", new HealthCheckOptions { Predicate = check => check.Tags.Contains("ready") });

app.MapControllers();

app.Run();

// Applies EF Core migrations (which include the seed data). Retries while the database
// is starting (e.g. SQL Server container), then logs and rethrows so the app fails fast.
static async Task MigrateDatabaseAsync(WebApplication app)
{
    const int maxAttempts = 10;
    using var scope = app.Services.CreateScope();
    var db = scope.ServiceProvider.GetRequiredService<HotelDbContext>();

    for (var attempt = 1; ; attempt++)
    {
        try
        {
            await db.Database.MigrateAsync();
            app.Logger.LogInformation("Database migration completed.");
            return;
        }
        catch (Exception ex) when (attempt < maxAttempts)
        {
            app.Logger.LogWarning(ex, "Database not ready, retrying ({Attempt}/{MaxAttempts})...", attempt, maxAttempts);
            await Task.Delay(TimeSpan.FromSeconds(3));
        }
        catch (Exception ex)
        {
            app.Logger.LogCritical(ex, "Database migration failed after {MaxAttempts} attempts.", maxAttempts);
            throw;
        }
    }
}
