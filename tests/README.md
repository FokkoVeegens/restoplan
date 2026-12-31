# Restoplan Application Tests

The [Playwright](https://playwright.dev/) smoke tests create and delete projects in the browser. Use only disposable test data. A fixed-owner smoke test, a CI run with a test issuer, and an interactive External ID sign-in verify different things.

## Local backend checks

1. From the repository root, use the .NET 10 SDK selected by `global.json` to restore, build, and test:

   ```powershell
   dotnet restore .\src\api\Restoplan.Api.sln --locked-mode
   dotnet build .\src\api\Restoplan.Api.sln --no-restore --configuration Release
   dotnet test .\src\api\Restoplan.Api.sln --no-build --configuration Release
   ```

2. Confirm the summary reports tests executed and no failures. The readiness and authorization tests need neither an emulator nor an Entra account. They verify:
   - `200 Healthy` when storage is available.
   - `503 Unhealthy` when storage is unavailable.
   - `401 Unauthorized` with no project data for anonymous project reads.

## Local fixed-owner smoke (no authentication)

1. Start the local Cosmos DB emulator. Set `DisableAuth=true` in the API's development settings and run the **Start API and Web** VS Code task. Restart the API whenever you change its settings.
2. Using Node.js 26, open a terminal in `tests`. Install dependencies and Chromium on first setup or when the required versions change:

   ```powershell
   npm ci
   npx playwright install chromium
   ```

3. Run `npx playwright test`. Use `--headed` or `--debug` to inspect the run.
   - Web app: `http://localhost:5173` by default; override with `REACT_APP_WEB_BASE_URL`.
   - API: `http://localhost:3100` by default; override with `VITE_API_BASE_URL`.
4. Confirm the test passes with `local-test-user` as the owner. This is not evidence that authentication works.

## Authenticated browser smoke (CI)

Push your branch and open the **CI** run for the commit under review in GitHub Actions. Check both jobs in the [CI workflow](../.github/workflows/ci.yml):

- **Build and Test Backend** passes the locked restore and executes backend tests.
- **Authenticated Browser Smoke** runs against the built API and web app with a fresh Cosmos DB emulator:
  - Anonymous `GET /health/ready` returns `200` before the smoke test and `503` after the job stops its emulator. Do not use `/projects` as a readiness probe.
  - `npx playwright test --config playwright.auth.config.ts` runs from `tests`. CI requires at least one pass with no skips, failures, or flaky results.

The job sets `DisableAuth=false` and uses a loopback HTTPS issuer with a fresh signing key and two short-lived synthetic identities. No Entra accounts or credentials are needed. Playwright attaches test tokens only to project requests to the local test API. The smoke test verifies:

- Anonymous and invalid-token requests return `401`.
- Each identity can create, list, and delete its own project in a separate browser context.
- Neither identity lists the other's project; a direct cross-owner read returns `404`.

### Reproduce the browser job locally

1. Use a disposable Ubuntu environment with Docker, .NET 10, Node.js 26, and OpenSSL. Never point this test at a deployed environment.
2. Follow the workflow's backend publish and frontend build steps. Then follow the **Authenticated Browser Smoke** setup and test steps, serving the local build outputs instead of downloading artifacts.
3. Use a private temporary directory outside the checkout for `RUNNER_TEMP`. Serve the web app at `http://localhost:3000` and the API at `http://localhost:3100`. Set `SMOKE_IDENTITIES_PATH` to the issuer's generated identities file; missing or non-distinct identities fail the test.
4. Remove the generated identities and keys when finished.

## Local API checks with authentication enabled

Set `DisableAuth=false` in the local development settings. Confirm the API has the intended External ID configuration and restart it with the emulator running. Then run these checks:

- **Authorization:** From the repository root, run `pwsh -File .\tests\phase2-auth-tests.ps1` to check anonymous and invalid-token rejection. This does not verify real sign-in.
- **Readiness:**
  1. With the API and emulator running, request `/health/ready` without a token and expect `200 Healthy`.
  2. If the emulator is dedicated and disposable, stop it without stopping the API. Repeat the request and expect `503 Unhealthy` without diagnostic details. Use the backend tests or CI instead of interrupting shared storage.
  3. If you stopped the emulator, restart it.

The Phase 3 isolation script without flags is a fixed-owner smoke test. Its `-UseRealTokens` mode requires two distinct External ID users and runs privately, outside CI.

## Before release: verify real External ID sign-in

1. Use the release candidate in a non-production environment with a dedicated test tenant or test accounts and disposable project data. Confirm:
   - `AzureAd__Instance`, `AzureAd__TenantId`, and `AzureAd__ClientId` match the intended tenant and API registration.
   - The registered sign-in client has the exact callback URI, is linked to the intended user flow, and requests `api://<api-client-id>/access_as_user`.
2. Open a fresh browser session and sign in as an invited test user, including email one-time passcode if configured. Confirm the callback returns to the client.
   - If the release includes the Restoplan sign-in UI, test through that UI.
   - Otherwise, for API-only verification, use an approved client registered in the same tenant that supports authorization code with PKCE and can call the API directly. Swagger UI on this branch is not an interactive sign-in client.
3. Check the API responses:
   - **Signed in:** Have the client use its **API access token**, not an ID token, for `GET /projects`. Expect `200` and only that account's test projects. Do not copy the token or export response bodies.
   - **Anonymous:** Without a session or bearer header, confirm `GET /projects` returns `401` with no project data and `GET /health/ready` returns `200 Healthy`.
4. Record only the candidate commit, environment, and pass/fail results. Label an API-only pass as such: it does not verify the Restoplan UI. A skipped check, a fixed-owner pass, or CI with the synthetic issuer is not evidence of real sign-in.

### Production verification

1. Before deployment, verify that production `DisableAuth` is unset or `false`. Never deploy the test issuer.
2. After deployment, repeat the anonymous readiness and `401` checks without reading project data.

### Evidence handling

- Use approved secret storage where credentials are required.
- Keep credentials, OTPs, access tokens, test keys, browser storage state, and user data out of source control, public logs, issues, and uploaded reports.
- Do not publish request headers, response bodies, traces, screenshots, or network captures from real sign-in.