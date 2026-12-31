# Copilot Instructions for Restoplan

Restoplan: React web app (src/web, Vite, TypeScript, Node.js 26) + C# minimal API (src/api, .NET 10) + Azure Cosmos DB for NoSQL. Deployed with `azd` (infra in infra/, Bicep). Auth uses Microsoft Entra External ID (JWT Bearer).

## Running the app locally — use the existing tooling, do not improvise

- **Preferred:** run the VS Code task `Start API and Web` (starts API on http://localhost:3100 and web on http://localhost:5173).
- **Alternative:** run `.\start-local.ps1` from the repo root. It frees ports 3100-3102/5173, ensures the Cosmos DB Emulator is running, builds the API, and starts everything.
- **Never** start the API with `dotnet run &` (PowerShell background job) — output becomes invisible and the job dies silently. If you must run it manually, use a dedicated terminal in the foreground.
- The API must be restarted after editing `src/api/appsettings.Development.json`.

## Local Cosmos DB (Windows Cosmos DB Emulator)

- Endpoint: `https://localhost:8081`, database name: `restoplan`.
- Configuration lives in `src/api/appsettings.Development.json` (`AZURE_COSMOS_ENDPOINT`, `AZURE_COSMOS_KEY`, `AZURE_COSMOS_DATABASE_NAME`). No environment variables are needed.
- The emulator key is a fixed, public, well-known constant. **Never type it from memory — copy it exactly:**
  `C2y6yDjf5/R+ob0N8A7Cgv30VRDJIWEHLM+4QDU5DE2nQ9nDuVTqobD4b8mGGyPMbIZnqyMsEcaGQy67XIw/Jw==`
- If Cosmos auth fails locally, first verify the key matches the constant above character-for-character. Do **not** search the registry or emulator config files for a key — it is not stored there and registry probes have hung for minutes.

## Local auth bypass

- `"DisableAuth": true` in `appsettings.Development.json` disables JWT validation and uses fixed owner `local-test-user`. This is how local tests run without real tokens.

## Tests

- Playwright smoke tests: `tests/` (`npx playwright test`).
- Auth tests: `pwsh -File tests/phase2-auth-tests.ps1` (or VS Code task `Test Phase 2 Auth (Automated)`).
- Data isolation tests: `pwsh -File tests/phase3-isolation-tests.ps1` (or VS Code task `Test Phase 3 Isolation (Automated)`); requires the API running on :3100.

## Documentation caveats

- `docs/PHASE*.md` are **implementation plans**, not current-state documentation. Verify against the actual code before relying on them.
- The source of truth for local configuration is `src/api/appsettings.Development.json` and `.vscode/tasks.json`, not the README.
