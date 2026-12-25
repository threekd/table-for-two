<script setup lang="ts">
import { ref, computed, onMounted, onBeforeUnmount, watch } from "vue";
import { RotateCcw, RotateCw, Minus, Plus, X } from "@lucide/vue";
import {
  alphaBox,
  clamp,
  constrain,
  drawSource,
  encode,
  fit,
  outputSize,
  padded,
  render,
  sizeText,
  slots,
  type Box,
  type Slot,
  type Source,
} from "./image";
const p = defineProps<{ source: Source; avatar?: boolean }>();
const emit = defineEmits<{ close: []; reselect: []; confirm: [Slot, Blob] }>();
const root = ref<HTMLDialogElement>(),
  stage = ref<HTMLElement>(),
  canvas = ref<HTMLCanvasElement>(),
  preview = ref<HTMLCanvasElement>(),
  mini = ref<HTMLCanvasElement>();
const slot = ref(p.source.slot),
  cutout = computed(() => slot.value === "cutout_id");
const angle = ref(0),
  ratio = ref(p.avatar ? "1:1" : "4:3"),
  margin = ref(4),
  bg = ref("棋盘格"),
  error = ref(""),
  busy = ref(false),
  invalid = ref(false);
const w = ref(1),
  h = ref(1),
  scale = ref(1),
  box = ref<Box>({ x: 0, y: 0, w: 1, h: 1 });
const output = computed(() =>
  outputSize(box.value, p.avatar ? 512 : cutout.value ? 1200 : 1600),
);
const proportions = ["原图", "4:3", "1:1", "自由"];
const aspect = computed(() =>
  ratio.value === "原图"
    ? w.value / h.value
    : ratio.value === "1:1"
      ? 1
      : ratio.value === "4:3"
        ? 4 / 3
        : 0,
);
const zoom = computed(() =>
  Math.round(Math.max(w.value / box.value.w, h.value / box.value.h) * 100),
);
let alpha: Box | null = null;
function trim() {
  if (alpha) box.value = padded(alpha, w.value, h.value, margin.value);
}
function preset(value: string) {
  error.value = "";
  ratio.value = value;
  if (value !== "自由") box.value = fit(w.value, h.value, aspect.value);
}
function measure() {
  if (stage.value)
    scale.value = Math.min(
      stage.value.clientWidth / w.value,
      stage.value.clientHeight / h.value,
    );
}
function reset(rotation = 0) {
  angle.value = rotation;
  const c = canvas.value!;
  drawSource(c, p.source.bitmap, angle.value);
  w.value = c.width;
  h.value = c.height;
  measure();
  invalid.value = false;
  error.value = "";
  if (cutout.value) {
    preset("原图");
    try {
      alpha = alphaBox(c);
      invalid.value = !alpha;
      trim();
    } catch (e) {
      error.value = (e as Error).message;
      invalid.value = true;
    }
  } else if (p.avatar) preset("1:1");
  else preset(ratio.value === "自由" ? "原图" : ratio.value);
  refresh();
}
function refresh() {
  if (preview.value && canvas.value)
    render(preview.value, canvas.value, box.value, 360);
  if (mini.value && canvas.value)
    render(mini.value, canvas.value, box.value, 80);
}
watch(box, refresh, { flush: "post" });
const observer = new ResizeObserver(measure);
onMounted(() => {
  root.value!.showModal();
  observer.observe(stage.value!);
  reset();
});
onBeforeUnmount(() => {
  observer.disconnect();
  root.value?.close();
});
function magnify(amount: number) {
  const b = box.value;
  const factor = Math.min(
    Math.max(1 / b.w, 1 / b.h, zoom.value / clamp(amount, 100, 1000)),
    w.value / b.w,
    h.value / b.h,
  );
  box.value = constrain(
    {
      x: b.x + (b.w * (1 - factor)) / 2,
      y: b.y + (b.h * (1 - factor)) / 2,
      w: b.w * factor,
      h: b.h * factor,
    },
    w.value,
    h.value,
  );
}
let start: { x: number; y: number; b: Box; corner: string } | undefined;
function begin(e: PointerEvent) {
  const el = e.currentTarget as HTMLElement;
  el.setPointerCapture(e.pointerId);
  start = {
    x: e.clientX,
    y: e.clientY,
    b: box.value,
    corner: (e.target as HTMLElement).dataset.corner ?? "",
  };
}
function move(e: PointerEvent) {
  if (
    !start ||
    !(e.currentTarget as HTMLElement).hasPointerCapture(e.pointerId)
  )
    return;
  const { b, corner } = start,
    dx = (e.clientX - start.x) / scale.value,
    dy = (e.clientY - start.y) / scale.value;
  if (!corner) {
    box.value = constrain({ ...b, x: b.x + dx, y: b.y + dy }, w.value, h.value);
    return;
  }
  const left = corner.includes("l"),
    top = corner.includes("t");
  const maxW = left ? b.x + b.w : w.value - b.x,
    maxH = top ? b.y + b.h : h.value - b.y;
  let width = clamp(b.w + (left ? -dx : dx), Math.min(8, maxW), maxW),
    height = clamp(b.h + (top ? -dy : dy), Math.min(8, maxH), maxH);
  if (!cutout.value && aspect.value) {
    width = Math.min(
      Math.abs(dx) > Math.abs(dy) ? width : height * aspect.value,
      maxW,
      maxH * aspect.value,
    );
    height = width / aspect.value;
  }
  box.value = constrain(
    {
      x: left ? b.x + b.w - width : b.x,
      y: top ? b.y + b.h - height : b.y,
      w: width,
      h: height,
    },
    w.value,
    h.value,
  );
}
async function confirmImage() {
  if (busy.value || invalid.value) return;
  busy.value = true;
  try {
    emit(
      "confirm",
      slot.value,
      await encode(
        canvas.value!,
        box.value,
        cutout.value,
        p.avatar ? 512 : undefined,
      ),
    );
  } catch (e) {
    error.value = (e as Error).message;
  } finally {
    busy.value = false;
  }
}
</script>
<template>
  <dialog
    class="crop-modal"
    :class="{ 'avatar-crop': avatar }"
    ref="root"
    :aria-label="avatar ? '编辑头像' : '编辑' + slots[slot]"
    @cancel.prevent="!busy && emit('close')"
  >
    <div class="modal-heading">
      <strong>编辑{{ avatar ? "头像" : slots[slot] }}</strong
      ><button
        type="button"
        aria-label="关闭图片编辑"
        :disabled="busy"
        @click="emit('close')"
      >
        <X />
      </button>
    </div>
    <div class="crop-content" :inert="busy">
      <div class="crop-left">
        <div
          class="photo-stage"
          ref="stage"
          @wheel.prevent="magnify(zoom + ($event.deltaY < 0 ? 12 : -12))"
        >
          <div
            class="crop-frame"
            :data-bg="bg"
            :style="{ width: w * scale + 'px', height: h * scale + 'px' }"
          >
            <canvas ref="canvas" />
            <div
              class="crop-box"
              :style="{
                left: box.x * scale + 'px',
                top: box.y * scale + 'px',
                width: box.w * scale + 'px',
                height: box.h * scale + 'px',
              }"
              @pointerdown.prevent="begin"
              @pointermove="move"
              @lostpointercapture="start = undefined"
            >
              <i
                v-for="c in ['tl', 'tr', 'bl', 'br']"
                :key="c"
                :data-corner="c"
              />
            </div>
          </div>
        </div>
        <div class="crop-tools">
          <button
            type="button"
            title="逆时针旋转"
            @click="reset((angle + 270) % 360)"
          >
            <RotateCcw /></button
          ><button
            type="button"
            title="顺时针旋转"
            @click="reset((angle + 90) % 360)"
          >
            <RotateCw />
          </button>
          <button type="button" title="缩小" @click="magnify(zoom - 20)">
            <Minus /></button
          ><input
            type="range"
            aria-label="缩放"
            min="100"
            max="1000"
            :value="zoom"
            @input="magnify(Number(($event.target as HTMLInputElement).value))"
          /><button type="button" title="放大" @click="magnify(zoom + 20)">
            <Plus />
          </button>
          <button
            type="button"
            @click="
              ratio = '4:3';
              margin = 4;
              reset();
            "
          >
            重置
          </button>
        </div>
      </div>
      <div class="crop-options">
        <template v-if="avatar"
          ><b>头像预览</b
          ><button type="button" class="bordered" @click="emit('reselect')">
            重新选择
          </button></template
        >
        <template v-else-if="!cutout"
          ><b>裁剪比例</b>
          <div class="ratios">
            <button
              type="button"
              v-for="v in proportions"
              :key="v"
              :aria-pressed="v === ratio"
              @click="preset(v)"
            >
              {{ v }}
            </button>
          </div></template
        >
        <template v-else-if="invalid"
          ><p role="alert">
            {{ error || "这张图片没有透明区域，请使用透明 PNG 或 WebP。" }}
          </p>
          <button
            type="button"
            v-if="!error"
            class="bordered"
            @click="
              slot = 'cover_id';
              ratio = '4:3';
              reset();
            "
          >
            用作封面</button
          ><button type="button" @click="emit('reselect')">
            重新选择
          </button></template
        >
        <template v-else>
          <button type="button" class="bordered" @click="trim">
            自动去除透明边距</button
          ><label
            >保留边距 {{ margin }}%<input
              type="range"
              min="0"
              max="20"
              v-model.number="margin"
              @input="
                margin = Number(($event.target as HTMLInputElement).value);
                trim();
              "
          /></label>
          <label
            >预览背景<select v-model="bg">
              <option>棋盘格</option>
              <option>浅色</option>
              <option>深色</option>
            </select></label
          >
        </template>
        <b v-if="!avatar">展示预览</b>
        <canvas ref="preview" :data-bg="bg" /><canvas
          v-if="avatar"
          ref="mini"
          class="mini-avatar"
        />
        <small>{{ output.width }} × {{ output.height }} px</small>
        <p v-if="!invalid && error" role="alert">{{ error }}</p>
        <small>仅保存处理后的图片</small>
      </div>
    </div>
    <div class="modal-bottom">
      <small
        >原图　{{ source.bitmap.width }} × {{ source.bitmap.height }} ·
        {{ sizeText(source.size) }}</small
      >
      <button
        type="button"
        class="bordered"
        :disabled="busy"
        @click="emit('close')"
      >
        取消</button
      ><button
        type="button"
        class="accent"
        :disabled="busy || invalid"
        @click="confirmImage"
      >
        {{ busy ? "处理中…" : "确认使用" }}
      </button>
    </div>
  </dialog>
</template>
