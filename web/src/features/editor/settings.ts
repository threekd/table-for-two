import type { Summary } from "./types";
export function settings(d?: Summary) {
  return {
    category_id: d?.category?.id ?? null,
    tag_ids: d?.tags.map((t) => t.id) ?? [],
    summary: d?.summary ?? null,
    flavor: d?.flavor ?? null,
    is_listed: d?.is_listed ?? false,
    cover_id: d?.cover?.id ?? null,
    cutout_id: d?.cutout?.id ?? null,
  };
}
export type Settings = ReturnType<typeof settings>;
export const picture = (id: string, original = false) =>
  "/api/v1/media/" + id + "/content" + (original ? "?variant=original" : "");
