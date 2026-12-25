import { request, uploadPhoto } from "../account/api";
import type { Dish, Preview, Summary } from "../editor/types";
import type { Source } from "./package";
import { key } from "../library/catalog";

type Info = {
  markdown: string | null;
  kind: "recipe" | "invalid" | "template" | "dish_only";
  suggested_name: string | null;
  content_digest: string;
  parser_version: string;
  preview: Preview | null;
  issues: Preview["issues"];
  metadata: Record<string, unknown>;
  history: { raw: string }[];
  matches: { dish: Summary; reasons: string[] }[];
};
export type Row = Source & {
  id: number;
  name: string;
  info?: Info;
  selected: boolean;
  error: string;
  done?: string;
  dishId?: string;
  raw: string;
  existing?: Dish;
  fields: string[];
  restore: boolean;
  copy: boolean;
  without: boolean;
};
export const labels = ["全部", "可导入", "需核对", "重复", "异常", "已跳过"];
export function archived(r: Row) {
  return (
    r.info?.matches.length === 1 && r.info.matches[0].reasons.includes("digest")
  );
}
export function allowed(r: Row) {
  const p = r.info;
  return (
    !!p &&
    !r.done &&
    !r.error &&
    ["recipe", "dish_only"].includes(p.kind) &&
    p.matches.length < 2 &&
    !archived(r) &&
    (!r.copy || !p.matches.length)
  );
}
export function conflict(a: Row, b: Row) {
  if (a === b || !a.info || !b.info || !allowed(a) || !allowed(b)) return false;
  const x = a.info,
    y = b.info;
  return (
    x.content_digest === y.content_digest ||
    key(a.name) === key(b.name) ||
    !!(
      !a.copy &&
      !b.copy &&
      x.metadata.permalink &&
      String(x.metadata.permalink).trim() ===
        String(y.metadata.permalink ?? "").trim()
    ) ||
    !!(x.matches.length && x.matches[0].dish.id === y.matches[0]?.dish.id)
  );
}
export function status(r: Row, repeated: boolean): [number, string] {
  const p = r.info;
  if (r.done) return [5, r.done];
  if (r.error) return [4, "处理失败"];
  if (!p) return [0, "等待预览"];
  if (p.kind === "invalid") return [4, "格式有误"];
  if (p.kind === "template") return [5, "模板 · 跳过"];
  if (p.matches.length > 1) return [4, "匹配冲突"];
  if (archived(r)) return [5, "已归档 · 跳过"];
  if (repeated) return [3, "批内重复"];
  if (p.matches.length) return [3, r.selected ? "确认更新" : "已存在"];
  if (p.kind === "dish_only") return [2, "待补充"];
  return p.issues.length || r.warnings?.length ? [2, "需核对"] : [1, "可新建"];
}
function form(r: Row) {
  const f = new FormData();
  f.append("file", r.file);
  if (r.pack) f.append("package", JSON.stringify(r.pack));
  return f;
}
export async function inspect(r: Row, csrf: string, name = "") {
  r.selected = false;
  r.info = undefined;
  r.existing = undefined;
  r.error = "";
  r.fields = [];
  try {
    if (r.invalid) throw Error(r.invalid);
    if (!/\.(md|markdown)$/i.test(r.file.name))
      throw Error("请选择 Markdown 或 ZIP 文件");
    if (r.file.size > 1024 ** 2) throw Error("每份 Markdown 最多 1 MiB");
    r.raw = await r.file.text();
    const f = form(r);
    if (name) f.append("confirmed_name", name);
    if (r.copy) f.append("as_copy", "true");
    const data = await request<Info>("dish-imports/preview", "POST", f, csrf);
    r.info = data;
    r.name = data.suggested_name || name;
    if (data.matches.length === 1 && !archived(r)) {
      const target = data.matches[0].dish;
      const saved = await request<Dish>("dishes/" + target.id);
      if (target.rev !== saved.rev) throw Error("菜谱已更新，请重新核对");
      r.existing = saved;
    }
  } catch (e) {
    r.error = (e as Error).message;
  }
}
export async function commit(r: Row, csrf: string) {
  const p = r.info!,
    target = p.matches[0]?.dish;
  const f = form(r);
  const options: Record<string, unknown> = {
    fields: r.fields,
    restore_listing: r.restore,
  };
  for (const k of ["cover", "cutout"] as const) {
    const blob = r.images?.[k];
    if (!blob || r.without || (target && !r.fields.includes(k))) continue;
    const media = await uploadPhoto(
      blob,
      k === "cutout",
      csrf,
      new AbortController().signal,
      () => {},
    );
    options[k + "_id"] = media.id;
  }
  f.append(
    "decision",
    JSON.stringify({
      content_digest: p.content_digest,
      parser_version: p.parser_version,
      confirmed_name: r.name,
      action: target
        ? "update"
        : p.kind === "dish_only"
          ? "create_dish_only"
          : "create",
      target_id: target?.id,
      rev: target?.rev,
      matched_ids: p.matches.map((m) => m.dish.id),
      as_copy: r.copy,
      options,
    }),
  );
  const result = await request<{
    dish: Summary;
    outcome: "created" | "updated" | "skipped";
  }>("dish-imports/commit", "POST", f, csrf);
  r.done = { created: "已新建", updated: "已更新", skipped: "已跳过" }[
    result.outcome
  ];
  if (result.outcome !== "skipped") r.dishId = result.dish.id;
}

export function diff(left: string, right: string) {
  const lines = (text: string) => text.split(/\r?\n/).filter((s) => s.trim());
  const a = lines(left),
    b = lines(right);
  // Bound alignment work on large Markdown documents.
  if (a.length * b.length > 1000000 || a.length + b.length > 4000) return null;
  const grid = Array.from(
    { length: a.length + 1 },
    () => new Uint16Array(b.length + 1),
  );
  for (let i = a.length - 1; i >= 0; i--)
    for (let j = b.length - 1; j >= 0; j--)
      grid[i][j] =
        a[i] === b[j]
          ? grid[i + 1][j + 1] + 1
          : Math.max(grid[i + 1][j], grid[i][j + 1]);
  const result: { left: string; right: string; changed: boolean }[] = [];
  let i = 0,
    j = 0;
  while (i < a.length || j < b.length) {
    if (a[i] === b[j]) {
      result.push({ left: a[i++], right: b[j++], changed: false });
      continue;
    }
    const removed: string[] = [],
      added: string[] = [];
    while ((i < a.length || j < b.length) && a[i] !== b[j]) {
      if (j === b.length || (i < a.length && grid[i + 1][j] >= grid[i][j + 1]))
        removed.push(a[i++]);
      else added.push(b[j++]);
    }
    for (let k = 0; k < Math.max(removed.length, added.length); k++)
      result.push({
        left: removed[k] || "",
        right: added[k] || "",
        changed: true,
      });
  }
  return result;
}
