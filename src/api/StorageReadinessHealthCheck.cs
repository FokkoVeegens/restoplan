using Microsoft.Extensions.Diagnostics.HealthChecks;

namespace Restoplan.Api;

public sealed class StorageReadinessHealthCheck(ProjectsRepository repository) : IHealthCheck
{
    public async Task<HealthCheckResult> CheckHealthAsync(HealthCheckContext context, CancellationToken cancellationToken = default)
    {
        try
        {
            await repository.CheckAvailabilityAsync(cancellationToken);
            return HealthCheckResult.Healthy("Storage is available.");
        }
        catch (Exception ex) when (!cancellationToken.IsCancellationRequested)
        {
            // The exception is logged by the health check service; the HTTP response only exposes the status.
            return new HealthCheckResult(context.Registration.FailureStatus, "Storage is unavailable.", ex);
        }
    }
}
