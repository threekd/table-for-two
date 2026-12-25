import { checkInstance, expired } from "../account/api";
export async function downloadDishes(
  ids: string[],
  csrf: string,
  format: "markdown" | "package" = "markdown",
  filename?: string,
) {
  await checkInstance();
  const res = await fetch("/api/v1/dish-exports", {
    redirect: "error",
    cache: "no-store",
    method: "POST",
    headers: { "Content-Type": "application/json", "X-CSRF-Token": csrf },
    body: JSON.stringify({ dish_ids: ids, format }),
    signal: AbortSignal.timeout(180000),
  });
  if (res.status === 401) expired.dispatchEvent(new Event("expired"));
  if (!res.ok) throw Error((await res.json()).message || "下载失败");
  const a = document.createElement("a");
  a.href = URL.createObjectURL(await res.blob());
  a.download =
    filename ||
    decodeURIComponent(
      res.headers.get("Content-Disposition")?.split("''")[1] ||
        "table-for-two.zip",
    );
  a.click();
  setTimeout(() => URL.revokeObjectURL(a.href), 30000);
}
