import { describe, expect, it } from "vitest";
import {
  bounds,
  constrain,
  fit,
  outputSize,
  padded,
  readPhoto,
} from "../src/features/editor/images/image";

describe("菜品图片", () => {
  it("居中裁剪，拖动至边界时仍保留选区大小", () => {
    expect(fit(800, 800, 4 / 3)).toEqual({ x: 0, y: 100, w: 800, h: 600 });
    expect(constrain({ x: -2, y: 500, w: 40, h: 50 }, 90, 100)).toEqual({
      x: 0,
      y: 50,
      w: 40,
      h: 50,
    });
  });
  it("保留半透明边缘，留白不超出原图", () => {
    const pixels = new Uint8ClampedArray(4 * 4 * 4);
    expect(() => bounds(pixels, 4, 4)).toThrow("完全透明");
    pixels[7] = 1;
    pixels[43] = 255;
    const box = bounds(pixels, 4, 4)!;
    expect(box).toEqual({ x: 1, y: 0, w: 2, h: 3 });
    expect(padded(box, 4, 4, 4)).toEqual({ x: 0, y: 0, w: 4, h: 4 });
    expect(bounds(pixels.fill(255), 4, 4)).toBeNull();
  });
  it("按长边缩小，不放大小图", () => {
    expect(outputSize(fit(2000, 1500, 4 / 3), 1600)).toEqual({
      width: 1600,
      height: 1200,
    });
    expect(outputSize(fit(100, 100, 1), 1200)).toEqual({
      width: 100,
      height: 100,
    });
  });
  it("拒绝错误格式和动画", async () => {
    await expect(readPhoto(new Blob(["GIF89a"]), "cover_id")).rejects.toThrow(
      "静态",
    );
    await expect(
      readPhoto(new Blob(["RIFF0000WEBPANIM0000"]), "cutout_id"),
    ).rejects.toThrow("动态");
  });
});
