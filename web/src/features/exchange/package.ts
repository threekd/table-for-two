import { BlobReader, ZipReader } from "@zip.js/zip.js";
import { readPhoto, type Slot } from "../editor/images/image";

const MiB = 1024 ** 2;
export const slots = ["cover", "cutout"] as const;
export type ImageKey = (typeof slots)[number];
export type PackageData = {
  category: string | null;
  summary: string | null;
  tags: { name: string; tone: number | null }[];
  is_listed: boolean;
  cover: string | null;
  cutout: string | null;
  cover_sha256?: string | null;
  cutout_sha256?: string | null;
};
export type Source = {
  file: File;
  pack?: PackageData;
  images?: Partial<Record<ImageKey, Blob>>;
  warnings?: string[];
  invalid?: string;
};

export async function unpack(file: File): Promise<Source[]> {
  if (file.size > 132 * MiB) throw Error("ZIP 不能超过 132 MiB，请分批导入");
  const reader = new ZipReader(new BlobReader(file), {
    useWebWorkers: false,
    checkSignature: true,
    checkOverlappingEntry: true,
  });
  const files = new Map<string, Blob>(),
    seen = new Set<string>();
  let size = 0;
  try {
    for await (const entry of reader.getEntriesGenerator()) {
      const path = entry.filename.replace(/\/$/, "");
      const normalized = path.normalize("NFKC").toLowerCase();
      if (
        !path ||
        normalized.length > 300 ||
        seen.size >= 510 ||
        seen.has(normalized) ||
        entry.encrypted ||
        /[\\:\x00-\x1f]/.test(normalized) ||
        normalized.split("/").some((s) => !s || s === "." || s === "..") ||
        normalized.split("/").length > 2
      )
        throw Error("ZIP 含不安全路径、重复文件、加密文件或条目过多");
      seen.add(normalized);
      if (entry.directory) continue;
      const cap = /\.(png|jpg|webp)$/i.test(path) ? 15 * MiB : MiB;
      if (
        !/\.(md|markdown|json|png|jpg|webp)$/i.test(path) ||
        entry.uncompressedSize > cap ||
        (size += entry.uncompressedSize) > 128 * MiB
      )
        throw Error("ZIP 文件类型不支持或解压后超过大小限制");
      let bytes = 0;
      const parts: ArrayBuffer[] = [];
      await entry.getData(
        new WritableStream<Uint8Array>({
          write(chunk) {
            bytes += chunk.byteLength;
            if (bytes > entry.uncompressedSize)
              throw Error("ZIP 实际大小超出声明");
            parts.push(new Uint8Array(chunk).buffer);
          },
        }),
      );
      if (bytes !== entry.uncompressedSize) throw Error("ZIP 文件不完整");
      files.set(path, new Blob(parts));
    }
  } finally {
    await reader.close();
  }
  const manifest = files.get("manifest.json");
  if (!manifest) {
    if (
      !files.size ||
      files.size > 100 ||
      [...files.keys()].some((s) => !/\.(md|markdown)$/i.test(s))
    )
      throw Error("请选择 Markdown 压缩包或包含 manifest.json 的完整菜谱包");
    return [...files].map(([path, blob]) => ({
      file: new File([blob], path.split("/").pop()!),
    }));
  }
  const { format, version, dishes } = JSON.parse(await manifest.text());
  if (format !== "table-for-two" || version !== 1)
    throw Error("无法识别菜谱包版本，请检查文件或升级服务");
  if (
    !Array.isArray(dishes) ||
    !dishes.length ||
    dishes.length > 100 ||
    new Set(dishes).size !== dishes.length
  )
    throw Error("菜谱清单无效或超过 100 份");
  const result: Source[] = [];
  for (const dir of dishes) {
    if (
      typeof dir !== "string" ||
      !dir ||
      dir.includes("/") ||
      dir.length > 120
    )
      throw Error("菜谱目录无效");
    const body = files.get(dir + "/recipe.md"),
      meta = files.get(dir + "/dish.json");
    const source: Source = {
      file: new File(body ? [body] : [], dir + ".md"),
      warnings: [],
      images: {},
    };
    result.push(source);
    try {
      if (!body || !meta) throw Error("缺少 recipe.md 或 dish.json");
      const data: PackageData = JSON.parse(await meta.text());
      if (
        !data ||
        !Array.isArray(data.tags) ||
        data.tags.some((t) => typeof t?.name !== "string")
      )
        throw Error("菜品信息有误");
      for (const k of slots) {
        const name = data[k];
        if (!name) continue;
        if (
          typeof name !== "string" ||
          !new RegExp("^" + k + "\\.(png|jpg|webp)$").test(name)
        )
          throw Error("图片路径有误");
        const blob = files.get(dir + "/" + name);
        try {
          if (!blob) throw Error();
          const { bitmap } = await readPhoto(blob, (k + "_id") as Slot);
          bitmap.close();
          const hash = Array.from(
            new Uint8Array(
              await crypto.subtle.digest("SHA-256", await blob.arrayBuffer()),
            ),
            (n) => n.toString(16).padStart(2, "0"),
          ).join("");
          const field = k === "cover" ? "cover_sha256" : "cutout_sha256";
          if (data[field] && data[field] !== hash) throw Error();
          data[field] = hash;
          source.images![k] = blob;
        } catch {
          source.warnings!.push(
            (k === "cover" ? "封面" : "透明图") +
              "缺失或校验失败，本次不导入此图",
          );
          data[k] = null;
        }
      }
      source.pack = data;
    } catch (e) {
      source.invalid = (e as Error).message;
    }
  }
  return result;
}
