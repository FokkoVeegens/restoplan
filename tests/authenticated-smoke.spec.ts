import { expect, test, type BrowserContext, type Page } from "@playwright/test";
import { randomUUID } from "node:crypto";
import { readFileSync } from "node:fs";
import { createProject, deleteProject, isProjectsUrl } from "./project-smoke";

const apiOrigin = "http://localhost:3100";
const projectsUrl = `${apiOrigin}/projects`;

type Identity = { oid: string; token: string };

function isIdentity(value: unknown): value is Identity {
  return typeof value === "object" && value !== null
    && "oid" in value && typeof value.oid === "string" && value.oid.length > 0
    && "token" in value && typeof value.token === "string" && value.token.length > 0;
}

function readIdentities() {
  const path = process.env.SMOKE_IDENTITIES_PATH;
  if (!path) {
    throw new Error("SMOKE_IDENTITIES_PATH is required for authenticated smoke tests.");
  }
  const identities: unknown = JSON.parse(readFileSync(path, "utf8"));
  if (!Array.isArray(identities) || identities.length !== 2 || !identities.every(isIdentity)
      || identities[0].oid === identities[1].oid || identities[0].token === identities[1].token
      || identities.some(({ oid }) => oid === "local-test-user")) {
    throw new Error("Authenticated smoke tests require two distinct, non-fixed-owner identities.");
  }
  return identities;
}

async function openProjects(context: BrowserContext, identity: Identity) {
  // The SPA does not sign in yet. Attach the test bearer only to project calls sent to the CI API.
  await context.route(url => isProjectsUrl(url, apiOrigin), async route => {
    await route.continue({ headers: { ...route.request().headers(), authorization: `Bearer ${identity.token}` } });
  });
  const page = await context.newPage();
  await loadProjects(page);
  return page;
}

async function loadProjects(page: Page) {
  const [response] = await Promise.all([
    page.waitForResponse(response =>
      response.request().method() === "GET" && new URL(response.url()).origin === apiOrigin
      && new URL(response.url()).pathname === "/projects"),
    page.goto("/"),
  ]);
  expect(response.status(), "Authenticated browser GET /projects").toBe(200);
  return response.json();
}

test("authenticated browser create/delete with two isolated owners", async ({ browser, baseURL }) => {
  const [identityA, identityB] = readIdentities();
  for (const url of [projectsUrl, `${projectsUrl}/any-project-id`]) {
    const anonymous = await fetch(url);
    expect(anonymous.status, "The same API must reject anonymous project requests").toBe(401);
    expect(await anonymous.text()).toBe("");
  }
  const invalid = await fetch(projectsUrl, { headers: { Authorization: "Bearer invalid" } });
  expect(invalid.status, "The same API must reject invalid bearer tokens").toBe(401);

  const contextA = await browser.newContext({ baseURL });
  const contextB = await browser.newContext({ baseURL });
  try {
    const pageA = await openProjects(contextA, identityA);
    const pageB = await openProjects(contextB, identityB);
    const projectA = await createProject(pageA, apiOrigin, randomUUID(), identityA.oid);
    const projectB = await createProject(pageB, apiOrigin, randomUUID(), identityB.oid);

    for (const [page, identity, own, other] of [
      [pageA, identityA, projectA, projectB],
      [pageB, identityB, projectB, projectA],
    ] as const) {
      const projects = await loadProjects(page);
      expect(projects).toEqual([expect.objectContaining({ id: own.id, ownerId: identity.oid })]);
      await expect(page.getByRole("link", { name: own.name, exact: true })).toBeVisible();
      await expect(page.getByRole("link", { name: other.name, exact: true })).toHaveCount(0);
      const crossOwner = await fetch(`${projectsUrl}/${other.id}`, {
        headers: { Authorization: `Bearer ${identity.token}` },
      });
      expect(crossOwner.status, "Cross-owner project reads must return 404").toBe(404);
      await page.waitForURL(`**/projects/${own.id}`);
    }

    await deleteProject(pageA, apiOrigin, projectA);
    await deleteProject(pageB, apiOrigin, projectB);
    expect(await loadProjects(pageA)).toEqual([]);
    expect(await loadProjects(pageB)).toEqual([]);
  } finally {
    await Promise.all([contextA.close(), contextB.close()]);
  }
});
