import { expect, type Page } from "@playwright/test";

type CreatedProject = { id: string; name: string; ownerId: string };

export function isProjectsUrl(url: URL, apiOrigin: string) {
  return url.origin === apiOrigin && /^\/projects(?:\/|$)/.test(url.pathname);
}

export async function createProject(page: Page, apiOrigin: string, name: string, ownerId: string) {
  const created = page.waitForResponse(response =>
    response.request().method() === "POST" && isProjectsUrl(new URL(response.url()), apiOrigin));
  const input = page.getByPlaceholder("New Project");
  await input.fill(name);
  await input.press("Enter");

  const response = await created;
  expect(response.status(), "Browser POST /projects").toBe(201);
  const project: CreatedProject = await response.json();
  expect(project).toMatchObject({ name, ownerId });
  expect(project.id).toBeTruthy();
  await expect(page.getByRole("link", { name, exact: true })).toBeVisible();
  await page.waitForURL(`**/projects/${project.id}`);
  return project;
}

export async function deleteProject(page: Page, apiOrigin: string, { id, name }: CreatedProject) {
  const deleted = page.waitForResponse(response =>
    response.request().method() === "DELETE" && response.url() === `${apiOrigin}/projects/${id}`);
  await page.getByRole("button", { name: "Project Actions" }).click();
  await page.getByRole("menuitem", { name: "Delete Project" }).click();
  expect((await deleted).status(), "Browser DELETE /projects/:id").toBe(204);
  await expect(page.getByRole("link", { name, exact: true })).toHaveCount(0);
}
