// Run from web/ after building the image. No production env file or existing project.
import { chromium } from "@playwright/test";
import { execFileSync, spawnSync } from "node:child_process";
import {
  randomBytes,
  randomUUID,
  X509Certificate,
  createHash,
} from "node:crypto";
import { mkdirSync, readFileSync, existsSync, writeFileSync } from "node:fs";
import { resolve } from "node:path";
import { createServer } from "node:https";
import { request } from "node:http";
import assert from "node:assert/strict";

const prefix = "tft-drill-" + randomUUID();
const dir = resolve("../.local/rehearsals", prefix);
mkdirSync(dir, { recursive: true, mode: 0o700 });
const key = resolve(dir, "key.pem"),
  cert = resolve(dir, "cert.pem");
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
    key,
    "-out",
    cert,
    "-days",
    "1",
    "-subj",
    "/CN=127.0.0.1",
    "-addext",
    "subjectAltName=IP:127.0.0.1",
  ],
  { stdio: "ignore" },
);
const pub = new X509Certificate(readFileSync(cert)).publicKey.export({
  type: "spki",
  format: "der",
});
const pin = createHash("sha256").update(pub).digest("base64");
const origin = "https://127.0.0.1:19443";
const env = {
  ...process.env,
  TFT_PORT: "19080",
  TFT_IMAGE: "table-for-two:0.2.0-rc.1",
  TFT_SERVER_URL: origin,
  COMPOSE_DISABLE_ENV_FILE: "1",
};
let project = prefix;
const args = () => ["compose", "-f", "../deploy/compose.yaml", "-p", project];
const compose = (...cmd) =>
  execFileSync("docker", [...args(), ...cmd], {
    env,
    stdio: ["ignore", "pipe", "inherit"],
    maxBuffer: 32 * 1024 * 1024,
  });
const run = [
  "run",
  "--rm",
  "--no-deps",
  "-T",
  "app",
  "python",
  "-m",
  "app.snapshot",
];
const proxy = createServer(
  { key: readFileSync(key), cert: readFileSync(cert) },
  (req, res) => {
    const forward = request(
      {
        host: "127.0.0.1",
        port: 19080,
        method: req.method,
        path: req.url,
        headers: req.headers,
      },
      (reply) => {
        res.writeHead(reply.statusCode, reply.headers);
        reply.pipe(res);
      },
    );
    forward.on("error", () => {
      res.writeHead(502);
      res.end();
    });
    req.pipe(forward);
  },
);
const pwd = randomBytes(24).toString("hex");
const markdown = readFileSync("../docs/design/recipe-example.md", "utf8")
  .replaceAll("\r\n", "\n")
  .replaceAll("15ml", "12ml");
const photo = readFileSync(
  "../mobile/android/app/src/main/res/mipmap-hdpi/ic_launcher.png",
);
let browser, token, id, media;
async function api(path, data, mobile = false, status = 200) {
  const start = performance.now();
  const headers = {};
  if (mobile) headers.Authorization = "Bearer " + token;
  if (data && !(data instanceof FormData))
    headers["Content-Type"] = "application/json";
  const response = await fetch("http://127.0.0.1:19080/api/v1/" + path, {
    headers,
    method: data ? "POST" : "GET",
    redirect: "error",
    body: !data
      ? undefined
      : data instanceof FormData
        ? data
        : JSON.stringify(data),
  });
  assert.equal(response.status, status, path);
  const bytes = Buffer.from(await response.arrayBuffer());
  if (["media", "recipe-previews", "dishes/" + id].includes(path))
    console.log(
      path.split("/")[0],
      Math.round(performance.now() - start),
      "ms",
    );
  if (!response.headers.get("content-type").includes("json")) return bytes;
  return JSON.parse(bytes);
}
async function verify() {
  for (const username of ["chef", "guest"]) {
    token = (
      await api(
        "sessions",
        { username, password: pwd, client_kind: "mobile" },
        false,
        201,
      )
    ).access_token;
    assert.equal((await api("dishes", null, true)).items.length, 1);
    const dish = await api("dishes/" + id, null, true);
    assert.equal(dish.recipe.markdown, markdown);
    assert.equal(dish.cover.id, media);
    assert.deepEqual(
      await api("media/" + media + "/content?variant=original", null, true),
      photo,
    );
    assert.ok((await api("media/" + media + "/content", null, true)).length);
  }
}
try {
  await new Promise((ok, fail) =>
    proxy.once("error", fail).listen(19443, "127.0.0.1", ok),
  );
  compose("up", "-d", "--wait", "--no-build");
  assert.equal((await api("instance")).initialized, false);
  await api("missing", null, false, 404);
  compose(
    "exec",
    "-T",
    "app",
    "python",
    "-c",
    "from pathlib import Path; import os; assert os.getuid()==10001 and not any(Path('/srv').rglob('*.sqlite*')) and not Path('/srv/examples').exists() and not Path('/srv/node_modules').exists()",
  );
  const code = compose("exec", "-T", "app", "python", "-m", "app.setup")
    .toString()
    .trim();
  assert.ok(code.length === 43);
  browser = await chromium.launch({
    channel: process.env.BROWSER_CHANNEL || "chrome",
    args: ["--ignore-certificate-errors-spki-list=" + pin],
  });
  const page = await browser.newPage();
  await page.goto(origin);
  await page.getByLabel("初始化码", { exact: true }).fill(code);
  await page.getByLabel("餐桌名称").fill("发布演练");
  await page.getByRole("button", { name: "下一步" }).click();
  await page.getByLabel("用户名").fill("chef");
  await page.getByLabel("设置密码", { exact: true }).fill(pwd);
  await page.getByLabel("确认密码", { exact: true }).fill(pwd);
  await page.getByRole("button", { name: "创建餐桌" }).click();
  await page.getByLabel("账号菜单").click();
  await page.getByRole("button", { name: "家庭管理", exact: true }).click();
  await page.getByRole("button", { name: "家庭成员", exact: true }).click();
  await page.getByRole("button", { name: "邀请成员", exact: true }).click();
  const link = await page.getByLabel("邀请链接").inputValue();
  token = (
    await api(
      "invitations/redeem",
      {
        username: "guest",
        password: pwd,
        client_kind: "mobile",
        token: new URL(link).hash.slice(8),
      },
      false,
      201,
    )
  ).access_token;

  assert.ok((await api("recipe-previews", { markdown }, true)).can_save);
  const file = new FormData();
  file.set("file", new Blob([photo], { type: "image/png" }), "sample.png");
  media = (await api("media", file, true, 201)).id;
  id = (
    await api(
      "dishes",
      { markdown: markdown.replaceAll("12ml", "15ml"), cover_id: media },
      true,
      201,
    )
  ).id;
  await page.reload();
  await page.getByTitle("编辑 洋葱炒鸡蛋").click({ timeout: 10000 });
  await page.locator(".cm-content").focus();
  await page.keyboard.press("Control+a");
  await page.keyboard.insertText(markdown);
  await page.getByRole("button", { name: "保存", exact: true }).click();
  await page.getByText("已保存", { exact: true }).waitFor();
  await browser.close();
  browser = null;
  const exported = await api(
    "dish-exports",
    { format: "markdown", dish_ids: [id] },
    true,
  );
  assert.equal(exported.toString(), markdown);
  writeFileSync(resolve(dir, "export.md"), exported);
  const failed = spawnSync("docker", [...args(), ...run, "backup"], { env });
  assert.ok(
    failed.status !== 0 &&
      failed.stderr.toString().includes("Data volume busy"),
  );
  console.log(
    "PASS HTTPS, bootstrap, invite, preview, upload, export and lock",
  );
  compose("up", "-d", "--no-build", "--force-recreate", "--wait");
  await verify();
  console.log("PASS recreate and both accounts");
  compose("stop", "app");
  const archive = compose(...run, "backup");
  assert.equal(archive.subarray(0, 2).toString(), "PK");
  writeFileSync(resolve(dir, "snapshot.zip"), archive, { mode: 0o600 });
  project = prefix + "-restore";
  const restore = () =>
    spawnSync("docker", [...args(), ...run, "restore"], {
      input: archive,
      env,
    });
  const restored = restore();
  assert.equal(restored.status, 0, restored.stderr.toString());
  const refused = restore();
  assert.ok(
    refused.status !== 0 && refused.stderr.toString().includes("empty volume"),
  );
  compose("up", "-d", "--wait", "--no-build");
  await api("me", null, true, 401);
  await verify();
  console.log(
    "PASS restore, old session rejected, original and rebuilt thumbnail",
    prefix,
  );
} finally {
  await browser?.close();
  proxy.close();
  for (const name of new Set([project, prefix])) {
    project = name;
    compose("down", "--volumes");
  }
}
