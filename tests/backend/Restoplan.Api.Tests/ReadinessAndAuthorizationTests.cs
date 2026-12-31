using System.Net;
using Microsoft.AspNetCore.Builder;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Hosting.Server;
using Microsoft.AspNetCore.Hosting.Server.Features;
using Microsoft.Azure.Cosmos;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Restoplan.Api;

namespace Restoplan.Api.Tests;

[TestClass]
public sealed class ReadinessAndAuthorizationTests
{
    [TestMethod]
    public async Task Readiness_ReturnsHealthy_WhenStorageIsAvailable()
    {
        await using var host = await TestApiHost.StartAsync(storageAvailable: true, requireAuthorization: true);

        var response = await host.Client.GetAsync(RestoplanApiSetupExtensions.ReadinessPath);

        Assert.AreEqual(HttpStatusCode.OK, response.StatusCode);
        Assert.AreEqual("Healthy", await response.Content.ReadAsStringAsync());
    }

    [TestMethod]
    public async Task Readiness_ReturnsServiceUnavailableWithoutDetails_WhenStorageIsUnavailable()
    {
        await using var host = await TestApiHost.StartAsync(storageAvailable: false, requireAuthorization: true);

        var response = await host.Client.GetAsync(RestoplanApiSetupExtensions.ReadinessPath);

        Assert.AreEqual(HttpStatusCode.ServiceUnavailable, response.StatusCode);
        Assert.AreEqual("Unhealthy", await response.Content.ReadAsStringAsync());
    }

    [TestMethod]
    [DataRow("/projects")]
    [DataRow("/projects/some-project-id")]
    public async Task Projects_RejectAnonymousRequests_WhenAuthorizationIsEnabled(string path)
    {
        await using var host = await TestApiHost.StartAsync(storageAvailable: true, requireAuthorization: true);

        var response = await host.Client.GetAsync(path);

        Assert.AreEqual(HttpStatusCode.Unauthorized, response.StatusCode);
        Assert.AreEqual(string.Empty, await response.Content.ReadAsStringAsync());
    }

    private sealed class FakeProjectsRepository(CosmosClient client, IConfiguration configuration, bool storageAvailable)
        : ProjectsRepository(client, configuration)
    {
        public override Task CheckAvailabilityAsync(CancellationToken cancellationToken) =>
            storageAvailable
                ? Task.CompletedTask
                : Task.FromException(new CosmosException("Service unavailable", HttpStatusCode.ServiceUnavailable, 0, "activity", 0));
    }

    private sealed class TestApiHost(WebApplication app, CosmosClient cosmosClient, HttpClient client) : IAsyncDisposable
    {
        public HttpClient Client { get; } = client;

        public static async Task<TestApiHost> StartAsync(bool storageAvailable, bool requireAuthorization)
        {
            var builder = WebApplication.CreateBuilder(new WebApplicationOptions { EnvironmentName = "Production" });
            builder.WebHost.UseUrls("http://127.0.0.1:0");
            builder.Configuration.AddInMemoryCollection(new Dictionary<string, string?>
            {
                ["AZURE_COSMOS_DATABASE_NAME"] = "restoplan-tests",
                ["AzureAd:Instance"] = "https://login.invalid/",
                ["AzureAd:TenantId"] = "00000000-0000-0000-0000-000000000001",
                ["AzureAd:ClientId"] = "00000000-0000-0000-0000-000000000002",
            });

            // Never contacted: the fake repository replaces every storage call these tests make.
            var cosmosClient = new CosmosClient("https://127.0.0.1:1/", Convert.ToBase64String(new byte[64]));
            builder.Services.AddSingleton<ProjectsRepository>(
                new FakeProjectsRepository(cosmosClient, builder.Configuration, storageAvailable));
            builder.Services.AddRestoplanReadinessChecks();
            if (requireAuthorization)
            {
                builder.Services.AddRestoplanAuthorization(builder.Configuration);
            }

            var app = builder.Build();
            if (requireAuthorization)
            {
                app.UseAuthentication();
                app.UseAuthorization();
            }

            app.MapRestoplanEndpoints(requireAuthorization);
            await app.StartAsync();

            var address = app.Services.GetRequiredService<IServer>().Features.Get<IServerAddressesFeature>()!.Addresses.First();
            return new TestApiHost(app, cosmosClient, new HttpClient { BaseAddress = new Uri(address) });
        }

        public async ValueTask DisposeAsync()
        {
            Client.Dispose();
            await app.StopAsync();
            await app.DisposeAsync();
            cosmosClient.Dispose();
        }
    }
}
