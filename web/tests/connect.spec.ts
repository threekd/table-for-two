import { delayedEditing, workspace, compactEditor } from "./editing";
import { expect, test } from "@playwright/test";
import sample from "../../contracts/instance.json" with { type: "json" };
test("real instance, incompatible major and retry", async ({ page }) => {
  await page.goto("/");
  await expect(page.getByRole("heading")).toHaveText("创建我们的餐桌");
  await expect(page).toHaveTitle("创建餐桌 · Table for Two");
  await page.locator('link[rel="icon"]').evaluate(async (link) => {
    const icon = new Image();
    icon.src = (link as HTMLLinkElement).href;
    await icon.decode();
  });
  await page.screenshot({ path: "../.local/web-connection.png" });
  await page.route(
    "**/api/v1/instance",
    (route) => route.fulfill({ json: { ...sample, api_majors: [2] } }),
    { times: 1 },
  );
  await page.reload();
  await expect(page.getByRole("heading")).toHaveText("版本不兼容");
  await expect(page).toHaveTitle("版本不兼容 · Table for Two");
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
  test.setTimeout(90000);
  const password = "demo-password-only";
  await page.goto("/");
  await page
    .getByLabel("初始化码", { exact: true })
    .fill(process.env.TFT_TEST_CODE!);
  await page.getByLabel("餐桌名称").fill("周末小厨房");
  await page.getByRole("button", { name: "下一步" }).click();
  await page.getByRole("button", { name: "上一步" }).click();
  await expect(page.getByLabel("餐桌名称")).toHaveValue("周末小厨房");
  await page.getByRole("button", { name: "家庭时区" }).click();
  await page.getByPlaceholder("搜索城市或时区").fill("北京");
  await page.getByPlaceholder("搜索城市或时区").press("Enter");
  await page.getByRole("button", { name: "下一步" }).click();
  await page.screenshot({ path: "../.local/w08-admin.png" });
  await page.getByLabel("用户名").fill("alice");
  await page.getByLabel("设置密码", { exact: true }).fill(password);
  await page.getByLabel("确认密码", { exact: true }).fill(password + "x");
  await page.getByRole("button", { name: "创建餐桌" }).click();
  await expect(page.getByRole("alert")).toContainText("不一致");
  await page.getByLabel("设置密码", { exact: true }).fill(password);
  await page.getByLabel("确认密码", { exact: true }).fill(password);
  await page.getByRole("button", { name: "创建餐桌" }).click();
  await expect(page.getByLabel("账号菜单")).toContainText("alice");
  await page.reload();
  await page.getByLabel("账号菜单").click();
  await page.getByRole("button", { name: "家庭管理", exact: true }).click();
  await page.getByRole("button", { name: "家庭成员", exact: true }).click();
  await page.getByRole("button", { name: "邀请成员", exact: true }).click();
  await expect(page.getByRole("img", { name: "单次邀请二维码" })).toBeVisible();
  const link = await page.getByLabel("邀请链接").inputValue();
  const other = await browser.newPage();
  await other.goto(link);
  await expect(other.getByText(/周末小厨房/)).toBeVisible();
  expect(other.url()).not.toContain("#");
  await other.setViewportSize({ width: 375, height: 810 });
  await other.screenshot({ path: "../.local/w08-join.png" });
  await other.setViewportSize({ width: 1280, height: 800 });
  await other.getByLabel("用户名").fill("bob");
  await other.getByLabel("设置密码", { exact: true }).fill(password);
  await other.getByLabel("确认密码", { exact: true }).fill(password);
  await other.getByRole("button", { name: "加入餐桌" }).click();
  await expect(other.getByLabel("账号菜单")).toContainText("bob");
  await other.getByLabel("账号菜单").click();
  await other.getByRole("button", { name: "我的家庭" }).click();
  await expect(other.getByLabel("餐桌名称")).toHaveAttribute("readonly", "");
  await other.getByRole("button", { name: "家庭成员", exact: true }).click();
  await expect(other.locator(".acct-item")).toHaveCount(2);
  await expect(other.locator(".acct-panel")).not.toContainText("@alice");
  await expect(other.getByRole("button", { name: "邀请成员" })).toHaveCount(0);
  await expect(other.getByText("邀请记录")).toHaveCount(0);
  await other.getByLabel("关闭设置").click();
  await other.getByLabel("账号菜单").click();
  await expect(page.getByText(/新成员已加入餐桌/)).toBeVisible({
    timeout: 11000,
  });
  await other.getByText("退出登录").click();
  await expect(other.getByText("欢迎回来")).toBeVisible();
  await expect(other).toHaveTitle("登录 · Table for Two");
  await other.getByRole("button", { name: "忘记密码？" }).click();
  await other.getByText("知道了").click();
  await other.goto("about:blank");
  await other.goto(link);
  await expect(other.getByRole("alert")).toContainText("失效");
  await other.getByText("返回登录").click();
  await other.goto("about:blank");
  await other.goto("/#download");
  await other.getByLabel("用户名").fill("bob");
  await other.getByLabel("密码", { exact: true }).fill(password);
  await other.getByRole("button", { name: "登录" }).click();
  await expect(other.getByLabel("账号菜单")).toContainText("bob");
  await expect(other.getByLabel("下载 App")).toContainText("在线更新");
  const download = other.waitForEvent("download");
  await other.getByText(/下载 APK/).click();
  expect((await download).suggestedFilename()).toBe(
    "Table-for-Two-0.2.2-20.apk",
  );
  await other.getByLabel("关闭下载").click();
  await page.reload();
  await expect(page.getByLabel("账号菜单")).toContainText("alice");
  const fs = await import("node:fs");
  const preview = JSON.parse(
    fs.readFileSync("../contracts/recipe-preview.json", "utf8"),
  );
  await page.setViewportSize({ width: 1480, height: 910 });
  await test.step("W04 editor and drafts", () => workspace(page));
  await page.getByText("使用示例").click();
  await expect(page.locator(".paper .step")).toHaveCount(
    preview.content.steps.length,
  );
  const paper = page.locator(".paper");
  await expect(paper.locator("summary mark")).toHaveText([
    "食材清单",
    "准备工作",
    "制作步骤",
    "专业贴士",
  ]);
  await expect(paper.locator("[data-block=ingredients]")).toContainText(
    "12 项",
  );
  await expect(paper.locator(".ingredients small")).toHaveText(
    "能够均匀覆盖锅底",
  );
  await expect(paper.locator(".step .amounts")).toHaveCount(0);
  await page.screenshot({ path: "../.local/w04-ingredients.png" });
  await paper.locator(".prep input").first().check();
  await expect(paper.locator("[data-block=preparation]")).toContainText("1/3");
  await paper.locator(".prep input").first().uncheck();
  await page.getByTitle("定位第 4 步").click();
  await page.screenshot({ path: "../.local/w04-editor.png" });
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
  await expect(paper.locator('[data-block="steps-3"]')).toContainText(
    "生抽 15ml",
  );
  await expect(paper.locator(".step .amounts")).toHaveCount(0);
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
  await expect(other.getByText("本机已暂存", { exact: true })).toBeVisible();
  await page.getByTitle("返回菜谱库").click();
  await expect(page).toHaveTitle("菜谱库 · Table for Two");
  await page.locator(".row").click();
  await expect(page.locator(".ingredients").last()).toContainText("生抽 12ml");
  await expect(page).toHaveTitle("洋葱炒鸡蛋 · Table for Two");
  await other.close();
  await page.getByTitle("返回菜谱库").click();
  const more = page.getByLabel("更多", { exact: true });
  const openImport = async () => {
    await more.click();
    await page.getByRole("button", { name: "导入菜谱" }).click();
  };
  await test.step("simple dishes open from the library menu", async () => {
    await expect(page.locator(".catalog-title")).not.toContainText(
      /简单菜品|导入菜谱/,
    );
    await more.click();
    await page.getByTitle("添加简单菜品").click();
    await expect(page.locator(".simple-name input")).toBeVisible();
    await page.getByLabel("关闭设置").click();
  });
  await test.step("preview, confirm, download original and export", async () => {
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
    page.setDefaultTimeout(8000);
    await openImport();
    await dialog.locator(".x-drop").waitFor();
    await page.screenshot({ path: "../.local/w06-import.png" });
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
    await expect(dialog.getByText("导入 1 份", { exact: true })).toBeEnabled();
    await dialog.getByLabel("全选可导入项").uncheck();
    await dialog.getByLabel("全选可导入项").check();
    await page.screenshot({ path: "../.local/w06-review.png" });
    await dialog.getByLabel("选择 番茄汤.md").check();
    await dialog.getByText("洋葱炒鸡蛋.md").click();
    await expect(dialog.locator(".x-diff")).toContainText("生抽 12ml");
    await page.screenshot({ path: "../.local/w06-compare.png" });
    await dialog.getByText("导入 2 份", { exact: true }).click();
    await expect(dialog.getByText(/新建 2/)).toBeVisible();
    await dialog.getByText("查看本次导入").click();
    await expect(page.locator(".row")).toHaveCount(2);
    await page.getByText("清空筛选").click();
    await expect(page.locator(".row")).toHaveCount(3);
    await page.locator(".row").filter({ hasText: "香煎豆腐" }).click();
    await page.getByTitle("更多操作", { exact: true }).click();
    await page.getByText("导入记录").click();
    await dialog.getByText("历史制作记录").click();
    await expect(dialog.getByText(/初版/)).toBeVisible();
    const original = page.waitForEvent("download");
    await dialog.getByText("下载原件").click();
    expect(fs.readFileSync(await (await original).path())).toEqual(tofu.buffer);
    await close.click();
    await page.getByTitle("返回菜谱库").click();
    await openImport();
    await dialog.locator("input[type=file]").setInputFiles(tofu);
    await expect(
      dialog.locator(".x-files").getByText("已归档 · 跳过"),
    ).toBeVisible();
    await close.click();
    await page.getByLabel("更多", { exact: true }).click();
    await page.getByRole("button", { name: "导出菜谱" }).click();
    await dialog.getByText("完整菜谱包", { exact: true }).click();
    await page.screenshot({ path: "../.local/w06-export.png" });
    const zip = page.waitForEvent("download");
    await dialog.getByText("导出", { exact: true }).click();
    const downloaded = await zip;
    expect(downloaded.suggestedFilename()).toMatch(
      /^table-for-two_\d{8}\.zip$/,
    );
    await openImport();
    await dialog.locator("input[type=file]").setInputFiles({
      name: "recipes.zip",
      mimeType: "application/zip",
      buffer: fs.readFileSync(await downloaded.path()),
    });
    await expect(
      dialog.locator(".x-files").getByText("已存在", { exact: true }),
    ).toHaveCount(3);
    await dialog.getByText("另存为新菜品").click();
    await dialog.getByLabel("新菜名").fill("另存测试");
    await dialog.getByText("重新识别").click();
    await expect(dialog.locator(".x-files")).toContainText("另存测试");
    await close.click();
    page.setDefaultTimeout(30000);
  });
  await test.step("organize, upload and recover offline", async () => {
    const click = async (name: string) =>
      page.getByRole("button", { name, exact: true }).click();
    await click("新增分类");
    await page.getByLabel("分类名称").fill("家常菜");
    await page.getByLabel("分类名称").press("Enter");
    await expect(page.getByLabel("管理 家常菜")).toBeVisible();
    await page.screenshot({ path: "../.local/b5-taxonomy.png" });

    const fixture = async (opaque: boolean) =>
      Buffer.from(
        await page.evaluate((opaque) => {
          const canvas = document.createElement("canvas");
          canvas.width = 800;
          canvas.height = 600;
          const ctx = canvas.getContext("2d")!;
          if (opaque) {
            ctx.fillStyle = "#dca771";
            ctx.fillRect(0, 0, 800, 600);
          }
          ctx.fillStyle = "#fcf4e6";
          ctx.beginPath();
          ctx.ellipse(400, 300, 300, 222, 0, 0, Math.PI * 2);
          ctx.fill();
          ctx.translate(400, 300);
          ctx.rotate(-0.24);
          for (const x of [-182, -57, 68])
            for (const y of [-120, 10]) {
              ctx.fillStyle = "#af5422";
              ctx.fillRect(x, y, 110, 112);
              ctx.fillStyle = "#edac4c";
              ctx.fillRect(x, y, 110, 101);
              ctx.fillStyle = "#537d34";
              ctx.fillRect(x + 36, y + 30, 12, 28);
            }
          return canvas.toDataURL().split(",")[1];
        }, opaque),
        "base64",
      );
    const sampleImage = await fixture(true);
    await page.getByTitle("编辑 香煎豆腐").click();
    await click("菜品设置");
    await page.getByLabel("菜品简介").fill("清淡");
    await click("取消");
    await click("放弃修改");
    await click("菜品设置");
    await expect(page.getByLabel("菜品简介")).toHaveValue("");
    await page.getByLabel("所属分类").click();
    await page.locator(".choices").getByText("家常菜").click();
    await page.locator(".dish-settings .add-tag").click();
    await page.getByPlaceholder("搜索或新增标签").fill("咸鲜");
    await page.getByPlaceholder("搜索或新增标签").press("Enter");
    await expect(page.locator(".picker .chosen")).toContainText("咸鲜");
    await page.locator(".dish-settings .popup .accent").click();
    await page.getByLabel("菜品简介").fill("外酥里嫩，趁热吃。");
    await page.getByRole("switch").check();
    await page.getByLabel("上传菜品封面").setInputFiles({
      name: "brand.png",
      mimeType: "image/png",
      buffer: sampleImage,
    });
    await page.getByRole("dialog", { name: "编辑菜品封面" }).waitFor();
    await page.screenshot({ path: "../.local/w05-crop.png" });
    await page.getByTitle("顺时针旋转", { exact: true }).click();
    await click("1:1");
    await click("重置");
    await page.route("**/api/v1/media", (route) => route.abort(), { times: 1 });
    await click("确认使用");
    await click("重试上传");
    await expect(page.getByLabel("菜品封面操作")).toBeEnabled();
    await page.getByLabel("上传透明图").setInputFiles({
      name: "alpha.png",
      mimeType: "image/png",
      buffer: sampleImage,
    });
    await expect(page.getByText(/这张图片没有透明区域/)).toBeVisible();
    const chooser = page.waitForEvent("filechooser");
    await click("重新选择");
    await (
      await chooser
    ).setFiles({
      name: "cutout.png",
      mimeType: "image/png",
      buffer: await fixture(false),
    });
    await click("自动去除透明边距");
    await click("确认使用");
    await expect(page.getByLabel("透明图操作")).toBeEnabled();
    await click("查看预览");
    await page.getByLabel("实际尺寸").check();
    await expect(page.locator(".phone-item")).toContainText("咸鲜");
    await page.screenshot({ path: "../.local/w05-preview.png" });
    await click("Web 卡片");
    await expect(page.locator(".card-item")).toBeVisible();
    await click("Web 列表");
    await expect(page.locator(".list-item")).toBeVisible();
    await page.locator(".showcase .accent").click();
    await page.getByLabel("透明图操作").click();
    await click("移除透明图");
    await click("撤销移除");
    await page.screenshot({ path: "../.local/w05-drawer.png" });
    await page.screenshot({ path: "../.local/b5-settings.png" });
    const well = page.locator(".photo-main").first();
    for (const action of ["paste", "drop"]) {
      await well.evaluate(async (target, action) => {
        const file = await (
          await fetch(target.querySelector("img")!.src)
        ).blob();
        const data = new DataTransfer();
        data.items.add(new File([file], "test.webp", { type: file.type }));
        target.dispatchEvent(
          action === "paste"
            ? new ClipboardEvent("paste", {
                clipboardData: data,
                bubbles: true,
              })
            : new DragEvent("drop", { dataTransfer: data, bubbles: true }),
        );
      }, action);
      await page.getByLabel("关闭图片编辑").click();
    }
    await click("完成");
    await expect(page.locator(".peek")).toContainText("咸鲜");
    await expect(page.getByText("本机已暂存")).toBeVisible();
    const before = await page.locator(".miniature img").getAttribute("src");
    await page.route(
      "**" + before!.replace("/content", ""),
      (route) => route.fulfill({ status: 404, json: { code: "not_found" } }),
      { times: 1 },
    );
    const restored = page.waitForResponse(
      (r) => r.url().endsWith("/media?transparent=true") && r.status() === 201,
      { timeout: 10000 },
    );
    await page.reload();
    const replacement = await (await restored).json();
    await expect(page.locator(".miniature img")).toHaveAttribute(
      "src",
      "/api/v1/media/" + replacement.id + "/content",
    );
    await click("保存");
    await expect(page.getByText("已保存", { exact: true })).toBeVisible();
    await page.getByTitle("返回菜谱库").click();
    await expect(page.getByTitle("下架 香煎豆腐")).toBeVisible();
    await page.screenshot({ path: "../.local/b5-library.png" });
    await page.locator(".tax-name").filter({ hasText: "家常菜" }).click();
    await expect(page.locator(".row")).toHaveCount(1);
    await page.getByLabel("全选已加载菜品").check();
    await click("上下架");
    page.once("dialog", (d) => d.accept());
    await click("下架");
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
  await page.getByTitle("卡片视图").click();
  await expect(page.locator(".cards")).toBeVisible();
  expect(
    await page.evaluate(() => document.documentElement.scrollWidth),
  ).toBeLessThanOrEqual(390);
  await page.setViewportSize({ width: 1400, height: 900 });
  const action = async (name: string) =>
    page.getByRole("button", { name, exact: true }).click();
  await action("标签");
  await action("管理标签");
  await action("新增标签");
  await page.getByLabel("标签名称").fill("周末");
  await page.getByTitle("天蓝").click();
  await page.getByTitle("保存名称").click();
  await expect(page.getByTitle("编辑 周末")).toBeVisible();
  const tagRows = page.locator(".tax-list:not(.side) .tax-line");
  const topTag = tagRows.first().locator(".tax-label");
  const originalTop = await topTag.textContent();
  await page.getByTitle("拖动排序 周末").dragTo(tagRows.first(), {
    targetPosition: { x: 60, y: 5 },
  });
  await expect(topTag).toHaveText("周末");
  await page.screenshot({ path: "../.local/tag-order-draft.png" });
  await action("撤销");
  await expect(topTag).toHaveText(originalTop!);
  await action("重做");
  await action("保存排序");
  await expect(page.getByText("保存排序")).toHaveCount(0);
  await action("关闭");
  await action("标签");
  await action("管理标签");
  await expect(topTag).toHaveText("周末");
  await page.getByPlaceholder("搜索标签").fill("周末");
  await expect(tagRows.locator(".grip")).toHaveCount(0);
  await page.getByPlaceholder("搜索标签").clear();
  await page.getByLabel("标签排序方式").selectOption("frequent");
  await expect(tagRows.locator(".grip")).toHaveCount(0);
  await page.getByLabel("标签排序方式").selectOption("manual");
  await expect(topTag).toHaveText("周末");
  await page.screenshot({ path: "../.local/w03-tags.png" });
  await action("关闭");
  await page.getByTitle("列表视图").click();
  await action("新增分类");
  await page.getByLabel("分类名称").fill("汤类");
  await page.getByLabel("分类名称").press("Shift+Enter");
  await expect(page.getByLabel("分类名称")).toBeFocused();
  await page.getByLabel("分类名称").fill("新分类");
  await page.getByLabel("分类名称").press("Enter");
  await expect(page.getByLabel("管理 新分类")).toBeAttached();
  await action("管理 家常菜");
  await action("删除分类");
  await page.getByLabel("转移到").selectOption({ label: "新分类" });
  await action("确认删除");
  await expect(page.getByLabel("管理 家常菜")).toHaveCount(0);
  await expect(
    page.locator(".category").filter({ hasText: "新分类" }),
  ).toHaveCount(1);
  await page.locator(".tags").first().click();
  await page.getByPlaceholder("搜索或新增标签").fill("刚创建");
  await page.getByPlaceholder("搜索或新增标签").press("Enter");
  await expect(page.locator(".chosen").getByText("刚创建")).toBeVisible();
  await action("完成");
  await expect(page.locator(".tags").first()).toHaveAttribute("title", /刚创建$/);
  const checks = page.locator(".dishline input[type=checkbox]");
  await checks.first().click();
  await checks.last().click({ modifiers: ["Shift"] });
  await expect(page.locator(".bulk")).toContainText("已选 3");
  await page.getByTitle("卡片视图").click();
  await expect(page.locator(".cards .selected")).toHaveCount(3);
  await page.screenshot({ path: "../.local/w03-batch.png" });
  await action("管理标签");
  await page.locator(".choices").getByText("周末").click();
  page.once("dialog", (d) => d.accept());
  await action("完成");
  await expect(page.locator(".tags").filter({ hasText: "周末" })).toHaveCount(
    3,
  );
  await action("标签");
  for (const name of ["周末", "刚创建"])
    await page.locator(".choices").getByText(name).click();
  await action("应用");
  await expect(page.locator(".row")).toHaveCount(1);
  await action("清空筛选");
  await page.keyboard.press("Control+k");
  await expect(page.getByLabel("搜索菜名或食材")).toBeFocused();
  await page.keyboard.insertText("生抽");
  await expect(
    page.locator(".row").filter({ hasText: "洋葱炒鸡蛋" }),
  ).toHaveCount(1);
  await page.keyboard.press("Escape");
  await expect(page.locator(".row")).toHaveCount(3);
  await page.getByTitle("列表视图").click();
  await action("管理分类");
  await expect(page.getByRole("dialog").getByText("新分类")).toBeVisible();
  await action("关闭");
  await page
    .locator(".tools-row")
    .first()
    .getByTitle(/更多操作/)
    .click();
  await action("查看手机预览");
  await expect(page.locator(".paper")).toBeVisible();
  await action("关闭");
  await page.setViewportSize({ width: 390, height: 800 });
  await action("切换侧栏");
  await expect(page.locator("aside")).toBeVisible();
  await action("关闭侧栏");
  await expect(page.locator("aside")).toBeHidden();
  await page.screenshot({ path: "../.local/w03-narrow.png" });
  await test.step("W04 compact preview and save on exit", () =>
    compactEditor(page));
  await test.step("W06 complete package with photos and save as new", async () => {
    await page.setViewportSize({ width: 1440, height: 900 });
    page.setDefaultTimeout(8000);
    await page.getByTitle("更多操作 香煎豆腐", { exact: true }).click();
    await action("导出菜谱");
    const dialog = page.getByRole("dialog");
    await expect(dialog.locator(".x-format input").last()).toBeChecked();
    const download = page.waitForEvent("download", { timeout: 8000 });
    await dialog.getByRole("button", { name: "导出", exact: true }).click();
    const buffer = fs.readFileSync(await (await download).path());
    await openImport();
    await dialog
      .locator("input[type=file]")
      .setInputFiles({ name: "dish.zip", mimeType: "application/zip", buffer });
    await expect(dialog.locator(".x-package img")).toHaveCount(2);
    await dialog.getByText("另存为新菜品").click();
    await dialog.getByLabel("新菜名").fill("香煎豆腐（复刻）");
    await dialog.getByText("重新识别").click();
    await expect(dialog.getByText("导入 1 份", { exact: true })).toBeEnabled();
    await dialog.getByText("导入 1 份", { exact: true }).click();
    await dialog.getByText("查看本次导入").click();
    await expect(page.locator(".row")).toHaveCount(1);
    await expect(page.locator(".row")).toContainText("香煎豆腐（复刻）");
    await expect(page.locator(".category")).toContainText("新分类");
    await page.locator(".row").click();
    await action("菜品设置");
    await expect(page.locator(".photo-main img")).toHaveCount(2);
    await expect(page.getByRole("switch")).not.toBeChecked();
    await expect(page.getByLabel("菜品简介")).toHaveValue("外酥里嫩，趁热吃。");
    await action("取消");
    await page.getByTitle("返回菜谱库").click();
    await openImport();
    await dialog.locator("input[type=file]").setInputFiles([
      {
        name: "update.md",
        mimeType: "text/markdown",
        buffer: Buffer.from("# 香煎豆腐（复刻）\n## 做法\n1. 改用小火煎。"),
      },
      {
        name: "remove.md",
        mimeType: "text/markdown",
        buffer: Buffer.from("# 临时菜\n## 做法\n1. 翻炒"),
      },
    ]);
    await dialog.getByLabel("移除 remove.md").click();
    await dialog.getByText("更新已有菜谱").click();
    await dialog.getByText("导入 1 份", { exact: true }).click();
    await dialog.getByText("确认导入", { exact: true }).click();
    await expect(dialog.getByText(/更新 1/)).toBeVisible();
    await dialog.getByText("查看本次导入").click();
    await expect(page.locator(".category")).toContainText("新分类");
    await page.locator(".row").click();
    await expect(page.locator(".cm-content")).toContainText("改用小火煎");
    await action("菜品设置");
    await expect(page.locator(".photo-main img")).toHaveCount(2);
  });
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
    await client.getByLabel("密码", { exact: true }).fill(password);
    await client.getByRole("button", { name: "登录" }).click();
    await expect(client.getByLabel("账号菜单")).toBeVisible();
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
    await expect(member.getByLabel("账号菜单")).toBeVisible();
  });
  await page.getByLabel("账号菜单").click();
  page.setDefaultTimeout(7000);
  const click = async (name: string) =>
    page.getByRole("button", { name, exact: true }).click();
  await page.locator(".acct-identity").waitFor();
  await page.screenshot({ path: "../.local/w07-menu.png" });
  await click("个人设置");
  await page.getByLabel("昵称").fill("小厨");
  await click("账号安全");
  expect(
    await page.locator(".acct-sub").evaluate((el) => el.clientHeight),
  ).toBeLessThan(400);
  await click("继续编辑");
  await page.screenshot({ path: "../.local/w07-profile.png" });
  await page
    .getByLabel("上传头像")
    .setInputFiles(
      "../mobile/android/app/src/main/res/mipmap-hdpi/ic_launcher.png",
    );
  await page.getByRole("dialog", { name: "编辑头像" }).waitFor();
  await page.screenshot({ path: "../.local/w07-avatar.png" });
  await click("顺时针旋转");
  await expect(page.getByLabel("账号菜单")).not.toContainText("小厨");
  await click("确认使用");
  await expect(page.getByText(/头像已预览/)).toBeVisible();
  await click("保存修改");
  await expect(page.getByLabel("账号菜单")).toContainText("小厨");
  await click("餐桌设置");
  await page.getByLabel("餐桌名称").fill("午后厨房");
  await click("家庭时区");
  await page.getByPlaceholder("搜索城市或时区").fill("北京");
  await page.locator(".acct-zone-list>div button").first().click();
  await page.screenshot({ path: "../.local/w07-household.png" });
  await click("保存修改");
  await expect(page.locator(".logo small")).toHaveText("午后厨房");
  await click("家庭成员");
  await click("邀请成员");
  await expect(page.getByLabel("邀请链接", { exact: true })).toBeVisible();
  await expect(page.getByText(/截止时间/)).toBeVisible();
  await click("完成");
  await click("邀请成员");
  await expect(page.getByLabel("同时撤销之前的有效邀请")).toBeChecked();
  await click("生成新邀请");
  await click("撤销邀请");
  await click("撤销邀请");
  await expect(page.getByText("已撤销邀请")).toBeVisible();
  await expect(page.getByLabel("邀请链接")).toHaveCount(0);
  await expect(page.locator(".acct-sub")).toHaveCount(0);
  await page.screenshot({ path: "../.local/w07-members.png" });
  await page.setViewportSize({ width: 390, height: 820 });
  await page.screenshot({ path: "../.local/w07-mobile.png" });
  expect(
    await page
      .locator(".acct-content")
      .evaluate((el) => el.scrollWidth <= el.clientWidth),
  ).toBe(true);
  await page.setViewportSize({ width: 1440, height: 915 });
  await click("重置密码");
  await click("生成重置链接");
  const link = await page.getByLabel("重置链接", { exact: true }).inputValue();
  const other = await browser.newPage();
  await other.goto(link);
  await other.getByLabel("新密码", { exact: true }).fill("after-reset-1234");
  await other
    .getByLabel("确认新密码", { exact: true })
    .fill("after-reset-1234");
  expect(other.url()).not.toContain("#");
  await other.getByText("确认重置密码").click();
  await expect(other.getByText(/密码已重置/)).toBeVisible();
  await member.getByLabel("账号菜单").click();
  await member.getByRole("button", { name: "个人设置" }).click();
  await expect(member.getByText(/登录已失效/)).toBeVisible();
  await click("完成");
  await click("关于");
  await expect(page.locator(".acct-brand")).toBeVisible();
  await click("账号安全");
  await page.getByLabel("当前密码", { exact: true }).fill(password);
  await page
    .getByLabel("新密码", { exact: true })
    .fill("updated-alice-password");
  await page
    .getByLabel("确认新密码", { exact: true })
    .fill("updated-alice-password");
  await click("修改密码");
  await expect(page.getByText(/密码已修改/)).toBeVisible();
});
