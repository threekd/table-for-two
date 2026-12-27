import { describe, it, expect, vi } from "vitest";
vi.mock("vue", async (load) => ({
  ...(await load<typeof import("vue")>()),
  onBeforeUnmount: () => {},
}));
import { useOrder } from "../src/features/library/menuOrder";
describe("menu order", () => {
  it("keeps ids in their original group and only sends changed groups", () => {
    const o = useOrder();
    o.reset([
      { category_id: "a", order_version: "a1", ids: ["1", "2", "3"] },
      { category_id: null, order_version: "u1", ids: ["4"] },
    ]);
    o.move(0, "4", 0);
    expect(o.dirty.value).toBe(false);
    o.move(0, "3", 0);
    expect(o.changed.value.map((g) => g.ids)).toEqual([["3", "1", "2"]]);
    o.step();
    expect(o.dirty.value).toBe(false);
    o.step(true);
    expect(o.dirty.value).toBe(true);
    for (let i = 0; i < 60; i++) o.move(0, "3", i % 2 ? 0 : 1);
    expect(o.undoStack.value.length).toBe(50);
    o.reset(o.groups.value);
    expect(o.dirty.value).toBe(false);
  });
});
