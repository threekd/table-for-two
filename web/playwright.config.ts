import { defineConfig } from "@playwright/test";
if (!process.env.TFT_TEST_PIN)
  throw Error("Use pnpm e2e for isolated test data");
export default defineConfig({
  workers: 1,
  testDir: "tests",
  testMatch: "*.spec.ts",
  use: {
    baseURL: process.env.TFT_SERVER_URL,
    launchOptions: {
      args: [
        "--ignore-certificate-errors-spki-list=" + process.env.TFT_TEST_PIN,
      ],
    },
    channel: process.env.BROWSER_CHANNEL || "chrome",
  },
  webServer: [
    {
      command:
        "uv run --frozen --project ../server python -m uvicorn app.main:app --app-dir ../server --port 8000",
      port: 8000,
    },
    { command: "pnpm dev --strictPort", port: 5173 },
  ],
});
