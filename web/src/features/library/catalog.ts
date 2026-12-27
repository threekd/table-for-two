import { computed, ref, watch, type Ref } from "vue";
import type { Summary, Taxon } from "../editor/types";
export const colors = [
  "#e4f1d9",
  "#ffe7ce",
  "#fff0c4",
  "#ffdfd5",
  "#ede4f6",
  "#dcedfa",
  "#f9e0eb",
  "#eee3da",
];
export const colorNames = [
  "鼠尾草绿",
  "杏橙",
  "奶油黄",
  "珊瑚",
  "淡紫",
  "天蓝",
  "玫瑰粉",
  "可可",
];
export const tone = (t: Taxon) => t.tone ?? Number(BigInt(t.id) % 8n);
export const tint = (t: Taxon) => ({ backgroundColor: colors[tone(t)] });
export const key = (s: string) => s.normalize("NFKC").trim().toLowerCase();
export const nameOrder = new Intl.Collator("zh-Hans-CN-u-co-pinyin", {
  numeric: true,
});
export const frequent = (a: Taxon, b: Taxon) =>
  (b.dish_count ?? 0) - (a.dish_count ?? 0) ||
  nameOrder.compare(a.name, b.name);
export type Change =
  | { action: "listing"; is_listed: boolean }
  | { action: "category"; category_id: string | null }
  | { action: "add" | "remove" | "set"; tag_ids: string[] };
export function affected(d: Summary, c: Change) {
  if (c.action === "listing") return d.is_listed !== c.is_listed;
  if (c.action === "category")
    return (d.category?.id ?? null) !== c.category_id;
  const ids = d.tags.map((t) => t.id);
  return (
    c.tag_ids.some((id) => ids.includes(id) === (c.action === "remove")) ||
    (c.action === "set" && ids.length !== c.tag_ids.length)
  );
}
export const empty = () => ({ listed: "", steps: "", image: "" });
export function useCatalog(list: Ref<Summary[]>) {
  const query = ref(""),
    context = ref(""),
    tags = ref<string[]>([]),
    filter = ref(empty()),
    sort = ref("最近编辑"),
    limit = ref(30);
  const batch = ref<string[]>([]);
  const matches = computed(() =>
    list.value.filter((d) => {
      const ctx = context.value,
        f = filter.value,
        q = key(query.value);
      return (
        (!batch.value.length || batch.value.includes(d.id)) &&
        (!ctx ||
          (ctx === "missing"
            ? !d.has_steps
            : ctx === "none"
              ? !d.category
              : d.category?.id === ctx)) &&
        (!q || [d.name, ...d.ingredients].some((s) => key(s).includes(q))) &&
        tags.value.every((id) => d.tags.some((t) => t.id === id)) &&
        (!f.listed || String(d.is_listed) === f.listed) &&
        (!f.steps || String(d.has_steps) === f.steps) &&
        (!f.image || String(!!(d.cover || d.cutout)) === f.image)
      );
    }),
  );
  // Freeze edit timestamps across inline changes to keep the current row in place.
  const stamps = ref(new Map<string, string>());
  function resort() {
    stamps.value = new Map(list.value.map((d) => [d.id, d.updated_at]));
  }
  watch(sort, resort);
  watch(
    list,
    (rows) => {
      for (const d of rows)
        if (!stamps.value.has(d.id)) stamps.value.set(d.id, d.updated_at);
    },
    { immediate: true },
  );
  const ranks = ref(new Map<string, number>());
  const ordered = computed(() =>
    [...matches.value].sort((a, b) => {
      if (sort.value === "菜单顺序")
        return (
          (ranks.value.get(a.id) ?? Infinity) -
          (ranks.value.get(b.id) ?? Infinity)
        );
      if (sort.value === "最近编辑")
        return (
          (stamps.value.get(b.id) ?? b.updated_at).localeCompare(
            stamps.value.get(a.id) ?? a.updated_at,
          ) || Number(b.id) - Number(a.id)
        );
      if (sort.value === "最近创建")
        return (
          b.created_at.localeCompare(a.created_at) ||
          Number(b.id) - Number(a.id)
        );
      return (
        nameOrder.compare(a.name, b.name) * (sort.value === "菜名 A–Z" ? 1 : -1)
      );
    }),
  );
  const shown = computed(() => ordered.value.slice(0, limit.value));
  function clear() {
    batch.value = [];
    query.value = "";
    tags.value = [];
    filter.value = empty();
  }
  return {
    batch,
    context,
    query,
    tags,
    filter,
    sort,
    limit,
    ranks,
    ordered,
    shown,
    clear,
    resort,
  };
}
