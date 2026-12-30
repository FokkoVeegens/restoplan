using System.Security.Claims;

namespace Restoplan.Api;

public static class CurrentUser
{
    public static string GetOwnerId(this ClaimsPrincipal? user, bool authDisabled) =>
        authDisabled
            ? "local-test-user"
            : user!.FindFirstValue("http://schemas.microsoft.com/identity/claims/objectidentifier")
              ?? user!.FindFirstValue("oid")
              ?? throw new InvalidOperationException("Token has no oid claim.");
}
