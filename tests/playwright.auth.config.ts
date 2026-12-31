import { defineConfig } from "@playwright/test";
import config from "./playwright.config";

export default defineConfig(config, {
  testMatch: "authenticated-smoke.spec.ts",
  reporter: [["line"], ["html", { open: "never" }], ["json"]],
  use: {
    baseURL: "http://localhost:3000",
    trace: "off",
  },
});
