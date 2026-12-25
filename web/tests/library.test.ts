import { describe, expect, it } from "vitest";
import { nextTick, ref } from "vue";
import { affected, useCatalog } from "../src/features/library/catalog";
import type { Summary } from "../src/features/editor/types";

function dish(id: string, tags: string[]): Summary {
  return {
    id,
    name: id === "1" ? "豆腐" : "白菜",
    rev: 1,
    tags: tags.map((id) => ({ id, name: id, rev: 1 })),
    category: null,
    cover: null,
    cutout: null,
    summary: null,
    flavor: null,
    main_ingredients: [],
    ingredients: ["生抽"],
    is_listed: true,
    has_steps: true,
    created_at: id,
    updated_at: id,
  };
}

describe("菜谱库", () => {
  it("搜索配料，同时匹配多个标签，清空筛选保留侧栏", () => {
    const catalog = useCatalog(ref([dish("1", ["1", "2"]), dish("2", ["1"])]));
    catalog.context.value = "none";
    catalog.query.value = " 生抽 ";
    catalog.tags.value = ["1", "2"];
    expect(catalog.shown.value.map((d) => d.id)).toEqual(["1"]);
    catalog.filter.value.image = "true";
    expect(catalog.shown.value).toHaveLength(0);
    catalog.clear();
    expect(catalog.context.value).toBe("none");
    expect(catalog.shown.value).toHaveLength(2);
  });

  it("行内修改时保留顺序，显式排序时更新时间", async () => {
    const list = ref([dish("1", []), dish("2", [])]);
    const catalog = useCatalog(list);
    list.value = [{ ...list.value[0], updated_at: "3" }, list.value[1]];
    await nextTick();
    expect(catalog.shown.value[0].id).toBe("2");
    catalog.resort();
    expect(catalog.shown.value[0].id).toBe("1");
    catalog.sort.value = "菜名 A–Z";
    expect(catalog.shown.value[0].name).toBe("白菜");
  });

  it("批量操作只统计实际需要改动的菜品", () => {
    const d = dish("1", ["1", "2"]);
    expect(affected(d, { action: "add", tag_ids: ["1"] })).toBe(false);
    expect(affected(d, { action: "remove", tag_ids: ["3"] })).toBe(false);
    expect(affected(d, { action: "remove", tag_ids: ["2", "3"] })).toBe(true);
    expect(affected(d, { action: "set", tag_ids: ["2", "1"] })).toBe(false);
    expect(affected(d, { action: "category", category_id: null })).toBe(false);
    expect(affected(d, { action: "listing", is_listed: true })).toBe(false);
  });
});
