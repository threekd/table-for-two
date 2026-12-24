import { execFileSync } from "node:child_process";
import { randomUUID, X509Certificate, createHash } from "node:crypto";
import { mkdirSync, readFileSync, existsSync } from "node:fs";
import { resolve } from "node:path";

const dir = resolve("../.local/e2e", randomUUID());
mkdirSync(dir, { recursive: true });
const env = process.env;
env.TFT_ENVIRONMENT = "test";
env.TFT_DB_PATH = resolve(dir, "test.sqlite3");
env.TFT_TLS_CERT = resolve(dir, "cert.pem");
env.TFT_TLS_KEY = resolve(dir, "key.pem");
env.TFT_SERVER_URL = "https://127.0.0.1:15173";
const gitSsl = "C:/Program Files/Git/usr/bin/openssl.exe";
execFileSync(
  existsSync(gitSsl) ? gitSsl : "openssl",
  [
    "req",
    "-x509",
    "-newkey",
    "rsa:2048",
    "-nodes",
    "-keyout",
    env.TFT_TLS_KEY,
    "-out",
    env.TFT_TLS_CERT,
    "-days",
    "1",
    "-subj",
    "/CN=127.0.0.1",
    "-addext",
    "subjectAltName=IP:127.0.0.1",
  ],
  { stdio: "ignore" },
);
const cert = new X509Certificate(readFileSync(env.TFT_TLS_CERT));
env.TFT_TEST_PIN = createHash("sha256")
  .update(cert.publicKey.export({ type: "spki", format: "der" }))
  .digest("base64");
env.TFT_TEST_CODE = execFileSync(
  "uv",
  ["run", "--frozen", "python", "-m", "app.setup"],
  { cwd: "../server", encoding: "utf8" },
).trim();
execFileSync(
  process.execPath,
  ["node_modules/@playwright/test/cli.js", "test"],
  { stdio: "inherit" },
);
