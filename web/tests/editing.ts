import { expect, type Page } from "@playwright/test";

export async function delayedEditing(page: Page) {
  const body = page.locator(".cm-content");
  async function append(value: string) {
    await body.focus();
    await page.keyboard.press("Control+End");
    await page.keyboard.insertText(value);
  }
  let release!: () => void;
  const delay = new Promise<void>((resolve) => (release = resolve));
  const preview = "**/api/v1/recipe-previews";
  await page.route(preview, async (route) => {
    if (
      !route.request().postData()?.includes("慢预览") ||
      route.request().postData()?.includes("快预览")
    )
      return route.continue();
    await delay;
    await route.continue();
  });
  const waiting = page.waitForRequest(
    (r) =>
      r.url().endsWith("recipe-previews") && !!r.postData()?.includes("慢预览"),
  );
  await append("\n- 慢预览");
  await waiting;
  await append("\n- 快预览");
  await expect(page.locator(".paper")).toContainText("快预览");
  const late = page.waitForResponse((r) => r.url().endsWith("recipe-previews"));
  release();
  await late;
  await expect(page.locator(".paper")).toContainText("快预览");
  await page.unroute(preview);
  let resume!: () => void;
  const hold = new Promise<void>((resolve) => (resume = resolve));
  await page.route("**/api/v1/dishes/*", async (route) => {
    if (route.request().method() !== "PUT") return route.continue();
    await hold;
    await route.continue();
  });
  await page.getByRole("button", { name: "保存", exact: true }).click();
  await expect(page.getByText("保存中…")).toBeVisible();
  await append("\n- 发送后继续输入");
  resume();
  await expect(
    page.getByRole("button", { name: "保存", exact: true }),
  ).toBeEnabled();
  await expect(page.getByText("本机已暂存")).toBeVisible();
  await page.reload();
  await expect(body).toContainText("发送后继续输入");
  await page.unroute("**/api/v1/dishes/*");
  await page.getByRole("button", { name: "保存", exact: true }).click();
  await expect(page.getByText("已保存", { exact: true })).toBeVisible();
}

export async function workspace(page: Page) {
  const button = (name: string) =>
    page.getByRole("button", { name, exact: true });
  const body = page.locator(".cm-content");
  await page.getByTitle("新建菜谱").click();
  await expect(body).toBeFocused();
  await page.keyboard.insertText("校对测试");
  await expect(page.locator(".paper h2")).toContainText("校对测试");
  await page.keyboard.press("Control+a");
  await page.keyboard.insertText(
    "# 校对测试\n\n## 食材\n### 主料\n- 鸡蛋 3 个",
  );
  await page.keyboard.press("Enter");
  await page.keyboard.insertText("洋葱 1 个");
  await expect(body).toContainText("- 洋葱 1 个");
  const selected = page.locator(".cm-selectionBackground").first();
  await page.keyboard.press("Shift+Home");
  await expect(selected).toHaveCSS("background-color", "rgb(149, 203, 255)");
  await expect(body.locator(".cm-activeLine")).toHaveCSS(
    "background-color",
    "rgba(0, 0, 0, 0)",
  );
  await page.screenshot({ path: "../.local/markdown-selection.png" });
  await page.getByTitle("返回菜谱库").focus();
  await expect(selected).toHaveCSS("background-color", "rgb(200, 220, 239)");
  await body.focus();
  await page.keyboard.press("ArrowRight");
  await expect(selected).toHaveCount(0);
  await expect(body.locator(".cm-activeLine")).toHaveCSS(
    "background-color",
    "rgb(255, 240, 229)",
  );
  const line = await body.locator(".cm-activeLine").boundingBox();
  if (!line) throw Error("Missing ingredient line");
  await page.mouse.move(line.x + 22, line.y + line.height / 2);
  await page.mouse.down();
  await page.mouse.move(line.x + 90, line.y + line.height / 2, { steps: 6 });
  await page.mouse.up();
  await expect(selected).toHaveCSS("background-color", "rgb(149, 203, 255)");
  await page.keyboard.press("Control+End");
  await page.keyboard.press("Enter");
  await page.keyboard.press("Enter");
  await page.keyboard.insertText(
    "## 做法\n1. **备料** 切丝。\n2. **调味** 加入鸡蛋 3 个。",
  );
  await expect(page.locator(".step")).toHaveCount(2);
  await page.getByTitle("定位第 1 步").click();
  await expect(page.locator(".cm-activeLine")).toContainText("备料");
  await expect(page.locator(".step.matched")).toContainText("备料");
  await body.focus();
  await page.keyboard.press("Control+End");
  await page.getByTitle("快捷插入").click();
  await button("添加烹饪步骤").click();
  await page.keyboard.insertText("出锅");
  await page.keyboard.press("Tab");
  await page.keyboard.insertText("关火装盘。");
  await expect(body).toContainText("3. **出锅** 关火装盘。");
  await page.getByTitle("专注编辑").click();
  await expect(page.locator(".workspace .preview")).toBeHidden();
  await page.keyboard.press("Escape");
  await expect(page.locator(".workspace .preview")).toBeVisible();
  await page.getByTitle("快捷插入").click();
  await button("视频链接").click();
  await page.getByLabel("链接地址").fill("https://example.org/demo");
  await button("确认插入").click();
  await expect(page.locator(".paper a")).toHaveAttribute(
    "href",
    "https://example.org/demo",
  );
  await page.getByTitle("修改分类").click();
  await page.getByPlaceholder("搜索或新增分类").fill("验收分类");
  await page.getByPlaceholder("搜索或新增分类").press("Enter");
  await expect(page.locator(".meta-category")).toContainText("验收分类");
  await page.getByTitle("返回菜谱库").click();
  await button("保留草稿").click();
  await page.locator("nav").getByText("本机草稿").click();
  await button("恢复草稿").click();
  await expect(body).toContainText("校对测试");
  await expect(page.locator(".meta-category")).toContainText("验收分类");
  await page.getByTitle("返回菜谱库").click();
  await button("放弃修改").click();
  await expect(page.locator(".library nav")).toBeVisible();
  const sidebar = page.locator(".library aside");
  await expect(sidebar.getByText("待补菜谱")).toHaveCount(0);
  const categories = sidebar.locator(".tax-scroll .tax-name");
  await expect(categories.last()).toHaveAttribute("title", "未分类");
  await expect(categories.first()).toHaveAttribute("title", "验收分类");
  await categories.last().click();
  await expect(sidebar.locator(".tax-line.current")).toContainText("未分类");
  await expect(page.locator(".catalog .chosen")).toContainText("未分类");
  const all = sidebar.getByRole("button", { name: /全部菜品/ });
  await all.click();
  await expect(all).toHaveAttribute("aria-expanded", "true");
  await expect(categories.last()).toBeVisible();
  await expect(page.locator(".catalog .chosen")).toBeHidden();
  await all.click();
  await expect(all).toHaveAttribute("aria-expanded", "false");
  await expect(categories.last()).toBeHidden();
  await expect(sidebar.getByLabel("管理分类")).toBeVisible();
  await all.click();
  await expect(all).toHaveAttribute("aria-expanded", "true");
  await expect(categories.last()).toBeVisible();
}
export async function compactEditor(page: Page) {
  const button = (name: string) =>
    page.getByRole("button", { name, exact: true });
  await page.setViewportSize({ width: 1440, height: 930 });
  await page.getByTitle("新建菜谱").click();
  const body = page.locator(".cm-content");
  await expect(body).toBeFocused();
  await page.keyboard.press("Control+a");
  await page.keyboard.insertText(
    "# 洋葱炒蛋\n\n## 食材\n### 主料\n- 鸡蛋 3 个\n- 洋葱 1 个\n### 调料\n- 食用油 30ml\n- 生抽 15ml\n- 蚝油 10ml\n- 盐 2g\n\n## 备菜\n- 洋葱切丝，鸡蛋加盐打散。\n\n## 做法\n1. **炒鸡蛋** 热油倒入蛋液，炒至凝固后盛出。\n2. **炒洋葱** 锅中留底油，放入洋葱炒至透明。\n3. **调味** 加入生抽 15ml、蚝油 10ml，翻炒均匀。\n4. **出锅** 倒入鸡蛋，快速翻炒后装盘。",
  );
  await expect(page.locator(".step")).toHaveCount(4);
  await page.getByTitle("定位第 3 步").click();
  await expect(page.locator(".step.matched")).toContainText("调味");
  await page.mouse.move(5, 5);
  await page.screenshot({ path: "../.local/w04-overview.png" });
  await page.getByTitle("更多操作", { exact: true }).click();
  await button("编辑器偏好").click();
  await page.getByLabel("显示行号").uncheck();
  await expect(page.locator(".cm-lineNumbers")).toHaveCount(0);
  await page.getByLabel("显示行号").check();
  await page.keyboard.press("Escape");
  await page.setViewportSize({ width: 390, height: 820 });
  await button("预览").click();
  await expect(page.locator(".paper")).toBeVisible();
  await expect(body).toBeHidden();
  await page.screenshot({ path: "../.local/w04-phone.png" });
  await page.getByTitle("定位第 2 步").click();
  await expect(page.locator(".cm-activeLine")).toContainText("炒洋葱");
  await page.getByTitle("返回菜谱库").click();
  await button("保存并退出").click();
  await expect(
    page.locator(".row").filter({ hasText: "洋葱炒蛋" }),
  ).toHaveCount(1);
}
