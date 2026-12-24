import { expect, test } from "@playwright/test";
import sample from "../../contracts/instance.json" with { type: "json" };
test("real instance, incompatible major and retry", async ({ page }) => {
  await page.goto("/");
  await expect(page.getByRole("heading")).toHaveText("创建我们的餐桌");
  await page.screenshot({ path: "../.local/web-connection.png" });
  await page.route(
    "**/api/v1/instance",
    (route) => route.fulfill({ json: { ...sample, api_majors: [2] } }),
    { times: 1 },
  );
  await page.reload();
  await expect(page.getByRole("heading")).toHaveText("版本不兼容");
  await page.getByRole("button").click();
  await expect(page.getByRole("heading")).toHaveText("创建我们的餐桌");
});
test("invalid response never opens setup on a narrow screen", async ({
  page,
}) => {
  await page.setViewportSize({ width: 320, height: 640 });
  await page.route("**/api/v1/instance", (route) =>
    route.fulfill({ contentType: "text/html", body: "<html></html>" }),
  );
  await page.goto("/");
  await expect(page.getByRole("heading")).toHaveText("无法连接餐桌");
  expect(await page.locator("main").evaluate((el) => el.scrollWidth)).toBe(320);
});
test("timeout is not initialization", async ({ page }) => {
  await page.route("**/api/v1/instance", () => {});
  await page.goto("/");
  await expect(page.getByRole("heading")).toHaveText("连接超时", {
    timeout: 20000,
  });
});
test("create, join, reload, reject reuse and sign in again", async ({
  page,
  browser,
}) => {
  const password = "demo-password-only";
  await page.goto("/");
  await page.getByLabel("初始化码").fill(process.env.TFT_TEST_CODE!);
  await page.getByLabel("餐桌名称").fill("周末小厨房");
  await page.getByLabel("用户名").fill("alice");
  await page.getByLabel("设置密码").fill(password);
  await page.getByRole("button", { name: "创建餐桌" }).click();
  await expect(page.getByText("alice · 管理员")).toBeVisible();
  await page.reload();
  await page.getByText("邀请加入餐桌").click();
  await expect(page.getByRole("img", { name: "单次邀请二维码" })).toBeVisible();
  const link = await page.getByLabel("邀请链接").inputValue();
  const other = await browser.newPage();
  await other.goto(link);
  await expect(other.getByText(/周末小厨房/)).toBeVisible();
  expect(other.url()).not.toContain("#");
  await other.getByLabel("用户名").fill("bob");
  await other.getByLabel("设置密码").fill(password);
  await other.getByText("创建账号并加入").click();
  await expect(other.getByText("bob · 家庭成员")).toBeVisible();
  await expect(other.getByText("邀请加入餐桌")).toHaveCount(0);
  await other.getByText("退出登录").click();
  await expect(other.getByText("欢迎回来")).toBeVisible();
  await other.goto("about:blank");
  await other.goto(link);
  await expect(other.getByRole("alert")).toContainText("失效");
  await other.getByText("已有账号，去登录").click();
  await other.getByLabel("用户名").fill("bob");
  await other.getByLabel("密码").fill(password);
  await other.getByRole("button", { name: "登录" }).click();
  await expect(other.getByText("bob · 家庭成员")).toBeVisible();
  await page.reload();
  await expect(page.getByText("alice · 管理员")).toBeVisible();
  const fs = await import("node:fs");
  const preview = JSON.parse(
    fs.readFileSync("../contracts/recipe-preview.json", "utf8"),
  );
  await page.setViewportSize({ width: 1480, height: 910 });
  await page.getByText("使用示例").click();
  await expect(page.locator(".paper .step")).toHaveCount(
    preview.content.steps.length,
  );
  await page.screenshot({ path: "../.local/b3-editor.png" });
  const save = page.getByRole("button", { name: "保存", exact: true });
  await save.click();
  await expect(page.getByText("已保存", { exact: true })).toBeVisible();
  await page.screenshot({ path: "../.local/b3-web.png" });
  await other.reload();
  await other.locator(".row").filter({ hasText: "洋葱炒鸡蛋" }).click();
  await expect(other.locator(".ingredients").last()).toContainText("生抽 15ml");
  const source = page.locator(".cm-content");
  await source.focus();
  await page.keyboard.press("Control+a");
  const md = fs
    .readFileSync("../docs/design/recipe-example.md", "utf8")
    .replace("生抽 15ml", "生抽 12ml");
  await page.keyboard.insertText(md);
  await expect(page.locator(".ingredients").last()).toContainText("生抽 12ml");
  await expect(page.locator(".amounts")).toContainText("生抽 15ml");
  await other.reload();
  await other.locator(".row").click();
  await expect(other.locator(".ingredients").last()).toContainText("生抽 15ml");
  await page.keyboard.press("Control+s");
  await expect(page.getByText("已保存", { exact: true })).toBeVisible();
  await other.locator(".cm-content").focus();
  await other.keyboard.press("Control+End");
  await other.keyboard.insertText("\n- 我的编辑");
  await other.getByRole("button", { name: "保存", exact: true }).click();
  await expect(other.getByRole("alert")).toContainText("另一端");
  await expect(other.locator(".cm-content")).toContainText("我的编辑");
  await other.getByText("已核对，继续编辑本地版本").click();
  await expect(other.getByText("未保存", { exact: true })).toBeVisible();
  await page.getByTitle("返回菜谱库").click();
  await page.locator(".row").click();
  await expect(page.locator(".ingredients").last()).toContainText("生抽 12ml");
  await other.close();
});
