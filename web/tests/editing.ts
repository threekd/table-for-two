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
  await expect(page.getByText("未保存", { exact: true })).toBeVisible();
  await expect(page.getByText("本机已暂存")).toBeVisible();
  await page.reload();
  await expect(body).toContainText("发送后继续输入");
  await page.unroute("**/api/v1/dishes/*");
  await page.getByRole("button", { name: "保存", exact: true }).click();
  await expect(page.getByText("已保存", { exact: true })).toBeVisible();
}
