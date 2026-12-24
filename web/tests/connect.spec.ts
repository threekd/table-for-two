import { delayedEditing } from "./editing";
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
  test.setTimeout(60000);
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
  await page.getByTitle("返回菜谱库").click();
  await test.step("preview, confirm, download original and export", async () => {
    const importButton = page.getByRole("button", { name: "导入菜谱" });
    const dialog = page.getByRole("dialog");
    const close = dialog.getByRole("button", { name: "关闭" });
    const file = (name: string, text: string) => ({
      name: name + ".md",
      mimeType: "text/markdown",
      buffer: Buffer.from(text),
    });
    const tofu = file(
      "香煎豆腐",
      "---\ntitle: 香煎豆腐\ntags: [快手, 豆制品]\n---\n## 主材料\n- 豆腐 - 300克\n## 步骤\n1. **煎豆腐** 两面煎至金黄。\n2. 撒上葱花。\n## 历史记录\n::: timeline\n- v1\n  初版\n:::",
    );
    await importButton.click();
    await dialog
      .locator("input[type=file]")
      .setInputFiles([
        tofu,
        file("番茄汤", "# 番茄汤"),
        file("洋葱炒鸡蛋", "# 洋葱炒鸡蛋\n## 做法\n1. 翻炒"),
        file("README", "template"),
        file("甲", "# 青菜\n## 做法\n1. 炒"),
        file("乙", "# 青菜\n## 做法\n1. 煮"),
        file("格式错误", "---\ntitle: [\n---"),
      ]);
    await expect(dialog.getByText("格式有误", { exact: true })).toBeVisible();
    await expect(dialog.getByText("批内重复", { exact: true })).toHaveCount(2);
    await dialog.getByText("勾选无冲突新菜").click();
    await expect(dialog.getByText("确认导入 1 份")).toBeEnabled();
    await dialog.getByLabel("选择 番茄汤.md").check();
    await page.screenshot({ path: "../.local/b4-import.png" });
    await dialog.getByText("确认导入 2 份").click();
    await expect(dialog.getByText("已新建", { exact: true })).toHaveCount(2);
    await dialog.getByText("洋葱炒鸡蛋.md").click();
    await dialog.getByText("对照已保存正文").click();
    await expect(dialog.locator("pre").first()).toContainText("生抽 12ml");
    await close.click();
    await expect(page.locator(".row")).toHaveCount(3);
    await page.locator(".row").filter({ hasText: "香煎豆腐" }).click();
    await page.getByText("导入记录").click();
    await expect(dialog.getByText(/初版/)).toBeVisible();
    const original = page.waitForEvent("download");
    await dialog.getByText("下载原件").click();
    expect(fs.readFileSync(await (await original).path())).toEqual(tofu.buffer);
    await close.click();
    await page.getByTitle("返回菜谱库").click();
    await importButton.click();
    await dialog.locator("input[type=file]").setInputFiles(tofu);
    await expect(dialog.getByText("已归档 · 跳过")).toBeVisible();
    await close.click();
    await page.getByRole("button", { name: "导出菜谱" }).click();
    await dialog.getByText("全选").click();
    const zip = page.waitForEvent("download");
    await dialog.getByText("下载 ZIP").click();
    expect((await zip).suggestedFilename()).toBe("table-for-two.zip");
    await close.click();
  });
  await test.step("organize, upload and recover offline", async () => {
    const click = async (name: string) =>
      page.getByRole("button", { name, exact: true }).click();
    await click("分类与标签");
    await click("新建分类");
    await page.getByLabel("分类名称").fill("家常菜");
    await click("确认新建");
    await expect(page.getByTitle("移除 家常菜")).toBeVisible();
    await page.screenshot({ path: "../.local/b5-taxonomy.png" });
    await click("菜谱库");
    await page.getByTitle("编辑 香煎豆腐").click();
    const sampleImage = await page
      .locator(".logo svg")
      .screenshot({ omitBackground: true });
    await click("菜品设置");
    await page.getByLabel("口味").fill("清淡");
    await click("取消");
    await click("菜品设置");
    await expect(page.getByLabel("口味")).toHaveValue("");
    await page.getByLabel("所属分类").selectOption({ label: "家常菜" });
    await page.getByLabel("口味").fill("咸鲜");
    await page.getByLabel("菜品简介").fill("外酥里嫩，趁热吃。");
    await page.getByRole("switch").check();
    await page.getByLabel("上传菜品封面").setInputFiles({
      name: "brand.png",
      mimeType: "image/png",
      buffer: sampleImage,
    });
    await expect(page.getByTitle("移除菜品封面")).toBeVisible();
    await page.screenshot({ path: "../.local/b5-settings.png" });
    await click("完成");
    await expect(page.locator(".peek")).toContainText("咸鲜");
    await click("保存");
    await expect(page.getByText("已保存", { exact: true })).toBeVisible();
    await page.getByTitle("返回菜谱库").click();
    await expect(page.getByTitle("下架 香煎豆腐")).toBeVisible();
    await page.screenshot({ path: "../.local/b5-library.png" });
    await page.getByLabel("筛选分类").selectOption({ label: "家常菜" });
    await expect(page.locator(".row")).toHaveCount(1);
    await page.getByLabel("全选已加载菜品").check();
    await click("批量下架");
    await expect(page.getByTitle("上架 香煎豆腐")).toBeVisible();
    await page.locator(".row").click();
    await page.locator(".cm-content").focus();
    await page.keyboard.press("Control+End");
    await page.keyboard.insertText("\n\n## 提示\n- 暂存文字");
    await expect(page.getByText("本机已暂存")).toBeVisible();
    await page.evaluate(async () => {
      await navigator.serviceWorker.ready;
    });
    await page.context().setOffline(true);
    await page.reload();
    await expect(page.getByLabel("离线正文")).toHaveValue(/暂存文字/);
    await page.getByLabel("离线正文").press("Control+End");
    await page.keyboard.insertText("和离线修改");
    await expect(page.getByText(/已暂存到本机/)).toBeVisible();
    await page.context().setOffline(false);
    await page.reload();
    await expect(page.locator(".cm-content")).toContainText("和离线修改");
    await click("保存");
    await expect(page.getByText("已保存", { exact: true })).toBeVisible();
  });
  await test.step("ignore late previews and retain typing after save", () =>
    delayedEditing(page));
  await page.getByTitle("返回菜谱库").click();
  await page.setViewportSize({ width: 390, height: 800 });
  await page.getByTitle("网格").click();
  await expect(page.locator(".cards")).toBeVisible();
  expect(
    await page.evaluate(() => document.documentElement.scrollWidth),
  ).toBeLessThanOrEqual(390);
  await page.setViewportSize({ width: 1400, height: 900 });
  await page.getByRole("button", { name: "分类与标签" }).click();
  await page.getByTitle("合并 快手").click();
  await page.getByLabel("保留的标签").selectOption({ label: "豆制品" });
  await page.getByRole("button", { name: "确认合并" }).click();
  await expect(page.getByTitle("合并 快手")).toHaveCount(0);
  await page.getByTitle("移除 家常菜").click();
  await page.getByRole("button", { name: "确认移除" }).click();
  await expect(page.getByTitle("移除 家常菜")).toHaveCount(0);
});

test("manage profile, household, invites and reset a member", async ({
  page,
  browser,
}) => {
  test.setTimeout(60000);
  const member = await browser.newPage();
  const password = "demo-password-only";
  for (const [client, user] of [
    [page, "alice"],
    [member, "bob"],
  ] as const) {
    await client.goto("/");
    await client.getByLabel("用户名").fill(user);
    await client.getByLabel("密码").fill(password);
    await client.getByRole("button", { name: "登录" }).click();
    await expect(client.getByText("账号与设置")).toBeVisible();
  }
  await test.step("replaced instance cannot receive draft content", async () => {
    await member
      .locator(".row")
      .filter({ hasText: "洋葱炒鸡蛋" })
      .first()
      .click();
    await expect(member.locator(".paper .step").first()).toBeVisible();
    let leaked = false;
    member.on("request", (r) => {
      if (r.postData()?.includes("private-draft-7")) leaked = true;
    });
    await member.route(
      "**/api/v1/instance",
      async (route) => {
        expect((await route.request().allHeaders()).cookie).toBeUndefined();
        await route.fulfill({
          json: { ...sample, initialized: true, instance_key: "different" },
        });
      },
      { times: 1 },
    );
    await member.locator(".cm-content").focus();
    await member.keyboard.press("Control+End");
    await member.keyboard.insertText("private-draft-7");
    await expect(member.getByText(/登录已失效/)).toBeVisible();
    expect(leaked).toBe(false);
    await member.reload();
    await expect(member.getByText("账号与设置")).toBeVisible();
  });
  await page.getByText("邀请加入餐桌").click();
  await expect(page.getByLabel("邀请链接")).toBeVisible();
  await page.getByText("账号与设置").click();
  await page.getByLabel("昵称").fill("小厨");
  await page
    .getByLabel("更换头像")
    .setInputFiles(
      "../mobile/android/app/src/main/res/mipmap-hdpi/ic_launcher.png",
    );
  await expect(page.getByText(/头像已预览/)).toBeVisible();
  await page.getByText("保存设置").click();
  await expect(page.getByText("小厨 · 管理员")).toBeVisible();
  await page.getByText("家庭设置").click();
  await page.getByLabel("餐桌名称").fill("午后厨房");
  await page.getByText("保存设置").click();
  await expect(page.locator(".family")).toHaveText("午后厨房");
  await page.getByText("邀请记录").click();
  page.once("dialog", (d) => d.accept());
  await page.getByText("撤销邀请").click();
  await expect(page.getByText("已撤销邀请")).toBeVisible();
  await expect(page.getByLabel("邀请链接")).toHaveCount(0);
  await page.getByText("家庭成员").click();
  await page.getByText("生成重置链接").click();
  const link = await page.getByLabel("重置链接", { exact: true }).inputValue();
  const other = await browser.newPage();
  await other.goto(link);
  await other.getByLabel("设置密码").fill("after-reset-1234");
  expect(other.url()).not.toContain("#");
  await other.getByText("确认重置密码").click();
  await expect(other.getByText(/密码已重置/)).toBeVisible();
  await member.getByText("账号与设置").click();
  await member.getByText("重新加载", { exact: true }).click();
  await expect(member.getByText(/登录已失效/)).toBeVisible();
  await page.getByText("修改密码", { exact: true }).click();
  await page.getByLabel("当前密码").fill(password);
  await page.getByLabel("新密码").fill("updated-alice-password");
  await page.getByText("修改并重新登录").click();
  await expect(page.getByText(/密码已修改/)).toBeVisible();
});
