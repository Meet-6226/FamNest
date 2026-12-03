import { defineConfig } from "@playwright/test";

const origin = "http://127.0.0.1:3100";
export default defineConfig({
  testDir: "./e2e",
  use: { baseURL: origin, browserName: "chromium", channel: process.env.PLAYWRIGHT_CHANNEL },
  webServer: {
    command: "npm run start -- --hostname 127.0.0.1 --port 3100",
    url: origin,
    env: {
      APP_ORIGIN: origin,
      API_URL: "http://127.0.0.1:4100",
      SUPABASE_URL: "https://example.test",
      SUPABASE_PUBLISHABLE_KEY: "test-placeholder",
    },
  },
});
