using Microsoft.AspNetCore.Authentication.JwtBearer;
using Microsoft.AspNetCore.Diagnostics.HealthChecks;
using Microsoft.Extensions.Diagnostics.HealthChecks;
using Microsoft.Identity.Web;

namespace Restoplan.Api;

public static class RestoplanApiSetupExtensions
{
    public const string ApiScopePolicy = "ApiScope";
    public const string ReadinessPath = "/health/ready";
    private const string ReadyTag = "ready";

    public static IServiceCollection AddRestoplanAuthorization(this IServiceCollection services, IConfiguration configuration)
    {
        services
            .AddAuthentication(JwtBearerDefaults.AuthenticationScheme)
            .AddMicrosoftIdentityWebApi(configuration.GetSection("AzureAd"));

        services.AddAuthorization(options =>
        {
            options.AddPolicy(ApiScopePolicy, policy =>
                policy.RequireAuthenticatedUser()
                      .RequireClaim("http://schemas.microsoft.com/identity/claims/scope", "access_as_user"));
        });

        return services;
    }

    public static IServiceCollection AddRestoplanReadinessChecks(this IServiceCollection services)
    {
        services.AddHealthChecks()
            .AddCheck<StorageReadinessHealthCheck>(
                "storage",
                failureStatus: HealthStatus.Unhealthy,
                tags: [ReadyTag],
                timeout: TimeSpan.FromSeconds(5));

        return services;
    }

    public static WebApplication MapRestoplanEndpoints(this WebApplication app, bool requireAuthorization)
    {
        // Anonymous by design: the default response writer only emits "Healthy"/"Unhealthy",
        // and failures return 503 without exception details or project data.
        app.MapHealthChecks(ReadinessPath, new HealthCheckOptions
        {
            Predicate = registration => registration.Tags.Contains(ReadyTag),
        }).AllowAnonymous();

        var projects = app.MapGroup("/projects").MapRestoplanApi();
        if (requireAuthorization)
        {
            projects.RequireAuthorization(ApiScopePolicy);
        }

        return app;
    }
}
