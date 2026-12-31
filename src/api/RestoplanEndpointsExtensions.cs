using Microsoft.AspNetCore.Http.HttpResults;
using System.Security.Claims;

namespace Restoplan.Api
{
    public static class RestoplanEndpointsExtensions
    {
        public static RouteGroupBuilder MapRestoplanApi(this RouteGroupBuilder group)
        {
            group.MapGet("/", GetProjects);
            group.MapPost("/", CreateProject);
            group.MapGet("/{projectId}", GetProject);
            group.MapPut("/{projectId}", UpdateProject);
            group.MapDelete("/{projectId}", DeleteProject);
            return group;
        }

        public static async Task<Ok<IEnumerable<RestoplanProject>>> GetProjects(ProjectsRepository repository, ClaimsPrincipal user, IConfiguration config, int? skip = null, int? batchSize = null)
        {
            var ownerId = user.GetOwnerId(config.GetValue<bool>("DisableAuth"));
            return TypedResults.Ok(await repository.GetProjectsAsync(ownerId, skip, batchSize));
        }

        public static async Task<IResult> CreateProject(ProjectsRepository repository, ClaimsPrincipal user, IConfiguration config, CreateUpdateRestoplanProject project)
        {
            var ownerId = user.GetOwnerId(config.GetValue<bool>("DisableAuth"));
            var newProject = new RestoplanProject(project.name)
            {
                OwnerId = ownerId,
                Description = project.description,
                Brand = project.brand,
                Type = project.type
            };

            await repository.AddProjectAsync(newProject);

            return TypedResults.Created($"/projects/{newProject.Id}", newProject);
        }

        public static async Task<IResult> GetProject(ProjectsRepository repository, ClaimsPrincipal user, IConfiguration config, string projectId)
        {
            var ownerId = user.GetOwnerId(config.GetValue<bool>("DisableAuth"));
            var project = await repository.GetProjectAsync(ownerId, projectId);

            return project == null ? TypedResults.NotFound() : TypedResults.Ok(project);
        }

        public static async Task<IResult> UpdateProject(ProjectsRepository repository, ClaimsPrincipal user, IConfiguration config, string projectId, CreateUpdateRestoplanProject project)
        {
            var ownerId = user.GetOwnerId(config.GetValue<bool>("DisableAuth"));
            var existing = await repository.GetProjectAsync(ownerId, projectId);
            if (existing == null)
            {
                return TypedResults.NotFound();
            }

            existing.Name = project.name;
            existing.Description = project.description;
            existing.Brand = project.brand;
            existing.Type = project.type;
            existing.UpdatedDate = DateTimeOffset.UtcNow;

            await repository.UpdateProjectAsync(existing);

            return TypedResults.Ok(existing);
        }

        public static async Task<IResult> DeleteProject(ProjectsRepository repository, ClaimsPrincipal user, IConfiguration config, string projectId)
        {
            var ownerId = user.GetOwnerId(config.GetValue<bool>("DisableAuth"));
            if (await repository.GetProjectAsync(ownerId, projectId) == null)
            {
                return TypedResults.NotFound();
            }

            await repository.DeleteProjectAsync(ownerId, projectId);

            return TypedResults.NoContent();
        }
    }

    public record CreateUpdateRestoplanProject(string name, string? description = null, string? brand = null, string? type = null);
}