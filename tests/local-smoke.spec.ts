import { expect, test } from "@playwright/test";
import { randomUUID } from "node:crypto";
import { createProject, deleteProject } from "./project-smoke";

const apiOrigin = new URL(process.env.VITE_API_BASE_URL || "http://localhost:3100").origin;

test("local fixed-owner browser smoke (authentication disabled)", async ({ page, request }) => {
  const response = await request.get(`${apiOrigin}/projects`);
  expect(response.status(), "Start the local API with DisableAuth=true").toBe(200);
  await page.goto("/");
  const project = await createProject(page, apiOrigin, randomUUID(), "local-test-user");
  await deleteProject(page, apiOrigin, project);
});
