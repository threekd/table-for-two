import { describe, expect, it } from "vitest";
import { BlobWriter, TextReader, ZipWriter } from "@zip.js/zip.js";
import { unpack } from "../src/features/exchange/package";
import { diff } from "../src/features/exchange/review";

async function zip(entries: Record<string, string>) {
  const writer = new ZipWriter(new BlobWriter(), {
    useWebWorkers: false,
    level: 0,
  });
  for (const [path, data] of Object.entries(entries))
    await writer.add(path, new TextReader(data));
  return new File([await writer.close()], "recipes.zip");
}

describe("菜谱包", () => {
  it("拒绝目录穿越、重复路径和未知版本", async () => {
    for (const entries of [
      { "../bad.md": "# 错误" },
      { "a.md": "# 一", "A.md": "# 二" },
      {
        "manifest.json": JSON.stringify({
          format: "table-for-two",
          version: 2,
          dishes: ["饭"],
        }),
      },
    ] as Record<string, string>[]) {
      await expect(unpack(await zip(entries))).rejects.toThrow();
    }
  });
  it("导入普通 Markdown 压缩包", async () => {
    const files = await unpack(await zip({ "一.md": "# 一", "二.md": "# 二" }));
    expect(files.map((r) => r.file.name)).toEqual(["一.md", "二.md"]);
  });
  it("图片丢失时仍能核对正文，缺少必要文件只影响对应菜品", async () => {
    const result = await unpack(
      await zip({
        "manifest.json": JSON.stringify({
          format: "table-for-two",
          version: 1,
          dishes: ["面", "饭"],
        }),
        "面/recipe.md": "# 面",
        "面/dish.json": JSON.stringify({ tags: [], cover: "cover.png" }),
      }),
    );
    expect(result[0].warnings).toHaveLength(1);
    expect(await result[0].file.text()).toBe("# 面");
    expect(result[1].invalid).toContain("缺少");
  });
  it("对齐增删行并限制过大对比", () => {
    expect(diff("盐 1 克\n葱", "盐 2 克\n姜\n葱")).toEqual([
      { left: "盐 1 克", right: "盐 2 克", changed: true },
      { left: "", right: "姜", changed: true },
      { left: "葱", right: "葱", changed: false },
    ]);
    expect(diff("1\n".repeat(4100), "2")).toBeNull();
  });
});
