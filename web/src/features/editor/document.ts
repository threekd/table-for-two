import type { Preview } from "./types";
export const template =
  "# 菜名\n\n## 食材\n\n### 主料\n\n- \n\n### 调料\n\n- \n\n## 备菜\n\n- \n\n## 做法\n\n1. \n\n## 小贴士\n\n- \n\n## 参考资料\n\n- ";
export function outline(text: string) {
  return text.split("\n").flatMap((line, i) => {
    const m = line.match(/^ {0,3}(#{1,6})\s+(.+?)\s*$/);
    return m ? [{ level: m[1].length, title: m[2], line: i + 1 }] : [];
  });
}
export function positions(lines: Preview["lines"]) {
  return Object.entries(lines ?? {})
    .map(([key, line]) => ({ key, line }))
    .sort((a, b) => a.line - b.line);
}
export function checks(preview: Preview, duplicate: boolean) {
  const result = [...preview.issues];
  if (duplicate)
    result.push({
      message: "已有同名菜品，请修改菜名",
      severity: "error",
      line: preview.lines?.title ?? 1,
    });
  preview.content.ingredient_groups.forEach((g, i) =>
    g.items.forEach((t, j) => {
      if (!t.amount)
        result.push({
          message: t.name + " 未填写用量",
          severity: "warning",
          line: preview.lines?.["item-" + i + "-" + j] ?? null,
        });
    }),
  );
  preview.content.extra_sections.forEach((s, i) => {
    if (s.title)
      result.push({
        message: "「" + s.title + "」将作为自定义章节保留",
        severity: "warning",
        line: preview.lines?.["extra-" + i] ?? null,
      });
  });
  return result;
}
export function preference(name: string, initial: string) {
  const key = "tft.editor." + name;
  return {
    get: () => localStorage.getItem(key) ?? initial,
    set: (value: string) => localStorage.setItem(key, value),
  };
}
