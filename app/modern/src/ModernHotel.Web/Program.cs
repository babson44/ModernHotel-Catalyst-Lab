using Azure.Monitor.OpenTelemetry.AspNetCore;
using ModernHotel.Web.Services;

var builder = WebApplication.CreateBuilder(args);

// HotelApi:BaseUrl (env: HotelApi__BaseUrl). The legacy "ApiBaseUrl" key is still honoured.
var apiBaseUrl = builder.Configuration["HotelApi:BaseUrl"];
if (string.IsNullOrWhiteSpace(apiBaseUrl))
{
    apiBaseUrl = builder.Configuration["ApiBaseUrl"];
}
if (string.IsNullOrWhiteSpace(apiBaseUrl))
{
    throw new InvalidOperationException(
        "HotelApi:BaseUrl is not configured. Set it in configuration or the HotelApi__BaseUrl environment variable.");
}
// HttpClient relative paths ("api/...") need a trailing slash on the base address.
if (!apiBaseUrl.EndsWith('/'))
{
    apiBaseUrl += "/";
}

builder.Services.AddControllersWithViews()
    .AddJsonOptions(o => o.JsonSerializerOptions.Converters.Add(new System.Text.Json.Serialization.JsonStringEnumConverter()));

builder.Services.AddHttpClient<HotelApiClient>(client =>
{
    client.BaseAddress = new Uri(apiBaseUrl);
});

builder.Services.AddHealthChecks();

if (!string.IsNullOrWhiteSpace(Environment.GetEnvironmentVariable("APPLICATIONINSIGHTS_CONNECTION_STRING")))
{
    builder.Services.AddOpenTelemetry().UseAzureMonitor();
}

var app = builder.Build();

if (!app.Environment.IsDevelopment())
{
    app.UseExceptionHandler("/Dashboard/Index");
    app.UseHsts();
}

app.UseRouting();
app.UseAuthorization();
app.MapStaticAssets();

app.MapHealthChecks("/health");

app.MapControllerRoute(
    name: "default",
    pattern: "{controller=Dashboard}/{action=Index}/{id?}")
    .WithStaticAssets();

app.Run();
