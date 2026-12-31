using Microsoft.AspNetCore.Builder;
using Microsoft.AspNetCore.Routing;
using Microsoft.Extensions.DependencyInjection;
using Restoplan.Api;

namespace Restoplan.Api.Tests;

[TestClass]
public sealed class RestoplanEndpointsExtensionsTests
{
    [TestMethod]
    public void MapRestoplanApi_MapsAllProjectEndpoints()
    {
        var builder = WebApplication.CreateBuilder(new WebApplicationOptions { EnvironmentName = "Production" });
        builder.Services.AddSingleton<ProjectsRepository>();
        using var app = builder.Build();
        app.MapGroup("/projects").MapRestoplanApi();

        var routes = ((IEndpointRouteBuilder)app).DataSources
            .SelectMany(dataSource => dataSource.Endpoints)
            .OfType<RouteEndpoint>()
            .Select(endpoint => (
                Path: endpoint.RoutePattern.RawText?.TrimEnd('/'),
                Methods: endpoint.Metadata.GetMetadata<HttpMethodMetadata>()?.HttpMethods ?? Array.Empty<string>()))
            .ToArray();

        Assert.HasCount(5, routes);
        AssertRoute(routes, "/projects", "GET");
        AssertRoute(routes, "/projects", "POST");
        AssertRoute(routes, "/projects/{projectId}", "GET");
        AssertRoute(routes, "/projects/{projectId}", "PUT");
        AssertRoute(routes, "/projects/{projectId}", "DELETE");
    }

    private static void AssertRoute((string? Path, IReadOnlyList<string> Methods)[] routes, string path, string method)
    {
        Assert.IsTrue(
            routes.Any(route => route.Path == path && route.Methods.Contains(method)),
            $"Expected {method} {path} to be mapped.");
    }
}
