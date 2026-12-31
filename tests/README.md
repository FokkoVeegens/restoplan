# Restoplan Application Tests

The [Playwright](https://playwright.dev/) smoke tests create and delete projects in the browser. The local and authenticated runs are separate.

## Local fixed-owner smoke (no authentication)

Start the local stack with the **Start API and Web** VS Code task and set `DisableAuth=true` in the API's development settings. Use Node.js 26 and run from `tests`. Install dependencies and Chromium only on first setup or when the required versions change:

```powershell
npm ci
npx playwright install chromium
```

Run `npx playwright test` for the local check.

The defaults are `http://localhost:5173` for the web app and `http://localhost:3100` for the API. Override these with `REACT_APP_WEB_BASE_URL` and `VITE_API_BASE_URL` if needed. Use `--headed` or `--debug` to inspect the local run. The test verifies the `local-test-user` owner; a pass is not authentication evidence.

## Authenticated browser smoke (CI)

The **Authenticated Browser Smoke** CI job runs `npx playwright test --config playwright.auth.config.ts` against the built app and a fresh Cosmos DB emulator. It starts the API with `DisableAuth=false` and points its normal JWT bearer validation at an HTTPS issuer on the runner. The issuer generates a fresh signing key and two short-lived test identities per run; it uses no Entra accounts or secrets. Do not configure this issuer in deployed environments.

The test rejects anonymous and invalid-token requests on the same API the browser uses, then creates, lists, and deletes projects in two separate browser contexts. It checks that each project belongs to the identity that created it, that each identity only lists its own projects, and that direct cross-owner reads return `404`. The web app does not have a sign-in flow yet: Playwright attaches the bearer tokens only to project requests to the local CI API. This covers authenticated browser-to-API behavior, not interactive Entra sign-in.

The authenticated config requires `SMOKE_IDENTITIES_PATH` and fails if identities are missing or not distinct. CI also fails if no authenticated test passed or if any authenticated test was skipped.

## Manual API checks

- From the repository root, run `pwsh -File tests/phase2-auth-tests.ps1` with authentication enabled to check anonymous and invalid-token behavior. Add `-UseRealToken` to require a successful request with a real External ID token.
- `pwsh -File tests/phase3-isolation-tests.ps1` runs the fixed-owner smoke only. To run the separate authenticated isolation checks, restart the API with `DisableAuth=false` and use `-UseRealTokens` with two distinct External ID users. Missing tokens fail the requested authenticated checks.

See the [Phase 2 Testing Guide](../docs/PHASE2_API_AUTH.md) for manual sign-in details.