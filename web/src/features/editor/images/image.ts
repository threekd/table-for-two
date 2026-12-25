export const slots = { cover_id: "菜品封面", cutout_id: "透明图" } as const;
export type Slot = keyof typeof slots;
export type SavedPhotos = Partial<Record<Slot, { id: string; blob: Blob }>>;
export type Box = { x: number; y: number; w: number; h: number };
export type Source = { bitmap: ImageBitmap; size: number; slot: Slot };
export const sizeText = (bytes: number) =>
  bytes > 1048576
    ? (bytes / 1048576).toFixed(1) + " MB"
    : Math.max(1, Math.round(bytes / 1024)) + " KB";
export const clamp = (n: number, min: number, max: number) =>
  Math.min(Math.max(n, min), max);
export function fit(w: number, h: number, ratio: number): Box {
  const width = Math.min(w, h * ratio),
    height = width / ratio;
  return { x: (w - width) / 2, y: (h - height) / 2, w: width, h: height };
}
export function constrain(b: Box, w: number, h: number): Box {
  const width = clamp(b.w, 1, w),
    height = clamp(b.h, 1, h);
  return {
    w: width,
    h: height,
    x: clamp(b.x, 0, w - width),
    y: clamp(b.y, 0, h - height),
  };
}
export function bounds(pixels: Uint8ClampedArray, w: number, h: number) {
  let left = w,
    right = -1,
    top = h,
    bottom = -1,
    transparent = false;
  for (let i = 3; i < pixels.length; i += 4) {
    if (pixels[i] < 255) transparent = true;
    if (!pixels[i]) continue;
    const index = (i - 3) / 4,
      x = index % w,
      y = Math.floor(index / w);
    if (x < left) left = x;
    if (x > right) right = x;
    if (y < top) top = y;
    if (y > bottom) bottom = y;
  }
  if (right < 0) throw Error("图片完全透明，请重新选择");
  return transparent
    ? { x: left, y: top, w: right - left + 1, h: bottom - top + 1 }
    : null;
}
export function padded(b: Box, w: number, h: number, percent: number) {
  const space = Math.ceil((Math.max(b.w, b.h) * percent) / 100),
    x = Math.max(0, b.x - space),
    y = Math.max(0, b.y - space);
  return {
    x,
    y,
    w: Math.min(w, b.x + b.w + space) - x,
    h: Math.min(h, b.y + b.h + space) - y,
  };
}
export async function readPhoto(blob: Blob, slot: Slot): Promise<Source> {
  if (blob.size > 15 * 1024 * 1024) throw Error("图片不能超过 15 MiB");
  const data = new DataView(await blob.arrayBuffer());
  const invalid = "请选择静态 JPG、PNG 或 WebP 图片";
  if (data.byteLength < 12) throw Error(invalid);
  const png = data.getUint32(0) === 0x89504e47;
  const webp =
    data.getUint32(0) === 0x52494646 && data.getUint32(8) === 0x57454250;
  if (!webp && !png && data.getUint16(0) !== 0xffd8) throw Error(invalid);
  if (png || webp) {
    for (let i = png ? 8 : 12; i + 8 <= data.byteLength;) {
      const length = data.getUint32(png ? i : i + 4, webp),
        type = data.getUint32(png ? i + 4 : i);
      if ((png && type === 0x6163544c) || (webp && type === 0x414e494d))
        throw Error("暂不支持动态图片");
      i += png ? length + 12 : length + 8 + (length % 2);
    }
  }
  const bitmap = await createImageBitmap(blob, {
    imageOrientation: "from-image",
  }).catch(() => {
    throw Error("无法读取图片，请检查文件是否损坏");
  });
  if (bitmap.width * bitmap.height > 40000000) {
    bitmap.close();
    throw Error("图片不能超过 4000 万像素");
  }
  return { bitmap, slot, size: blob.size };
}
export function drawSource(
  canvas: HTMLCanvasElement,
  bitmap: ImageBitmap,
  rotation: number,
) {
  const swap = rotation % 180 !== 0;
  canvas.width = swap ? bitmap.height : bitmap.width;
  canvas.height = swap ? bitmap.width : bitmap.height;
  const ctx = canvas.getContext("2d", { willReadFrequently: true })!;
  ctx.translate(canvas.width / 2, canvas.height / 2);
  ctx.rotate((rotation * Math.PI) / 180);
  ctx.drawImage(bitmap, -bitmap.width / 2, -bitmap.height / 2);
  ctx.resetTransform();
}
export function alphaBox(canvas: HTMLCanvasElement) {
  return bounds(
    canvas.getContext("2d")!.getImageData(0, 0, canvas.width, canvas.height)
      .data,
    canvas.width,
    canvas.height,
  );
}
export function outputSize(box: Box, max: number) {
  const scale = Math.min(1, max / Math.max(box.w, box.h));
  return {
    width: Math.max(1, Math.round(box.w * scale)),
    height: Math.max(1, Math.round(box.h * scale)),
  };
}
export function render(
  canvas: HTMLCanvasElement,
  src: HTMLCanvasElement,
  box: Box,
  max: number,
) {
  const { width, height } = outputSize(box, max);
  canvas.width = width;
  canvas.height = height;
  const ctx = canvas.getContext("2d")!;
  ctx.imageSmoothingQuality = "high";
  ctx.drawImage(src, box.x, box.y, box.w, box.h, 0, 0, width, height);
}
export async function encode(
  src: HTMLCanvasElement,
  box: Box,
  cutout: boolean,
  max = cutout ? 1200 : 1600,
) {
  const canvas = document.createElement("canvas");
  render(canvas, src, box, max);
  if (cutout && !alphaBox(canvas))
    throw Error("裁剪后没有透明区域，请增加边距或重新选择");
  const blob = await new Promise<Blob>((resolve, reject) =>
    canvas.toBlob(
      (b) => (b ? resolve(b) : reject(Error("浏览器无法处理此图片"))),
      "image/webp",
      0.85,
    ),
  );
  if (blob.size > 15 * 1024 * 1024)
    throw Error("处理后的图片仍超过 15 MiB，请缩小裁剪范围");
  return blob;
}
