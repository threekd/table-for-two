import { readFileSync } from "node:fs";
import vue from "@vitejs/plugin-vue";
import { defineConfig } from "vitest/config";

const { TFT_TLS_CERT: cert, TFT_TLS_KEY: key } = process.env;
if (!!cert !== !!key) throw Error("Provide both TFT_TLS_CERT and TFT_TLS_KEY");
export default defineConfig({
  plugins: [vue()],
  server: {
    host: "127.0.0.1",
    https:
      cert && key
        ? { cert: readFileSync(cert), key: readFileSync(key) }
        : undefined,
    proxy: {
      "/api/": process.env.TFT_TEST_PIN
        ? "http://127.0.0.1:18000"
        : "http://127.0.0.1:8000",
    },
  },
  test: { include: ["tests/**/*.test.ts"] },
});
