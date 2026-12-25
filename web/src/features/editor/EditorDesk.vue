<script setup lang="ts">
import {
  computed,
  defineAsyncComponent,
  ref,
  onMounted,
  onBeforeUnmount,
  nextTick,
  watch,
} from "vue";
import { CheckCircle2, TriangleAlert } from "@lucide/vue";
import type { Preview, Options } from "./types";
import type { Settings } from "./settings";
import { checks, positions, outline, preference } from "./document";
import PhonePreview from "./PhonePreview.vue";
import Popup from "../library/Popup.vue";
const MarkdownEditor = defineAsyncComponent(
  () => import("./MarkdownEditor.vue"),
);
const p = defineProps<{
  text: string;
  preview?: Preview;
  status: string;
  fields: Settings;
  options: Options;
  duplicate: boolean;
  numbers: boolean;
  sync: boolean;
}>();
const emit = defineEmits<{
  change: [string, boolean, boolean];
  sync: [];
  save: [];
}>();
const editor = ref<{ go: (line: number) => void }>(),
  split = ref<HTMLElement>(),
  anchor = ref<HTMLElement>();
const narrow = window.matchMedia("(max-width:850px)");
const single = ref(narrow.matches),
  mode = ref<"both" | "edit" | "preview">(single.value ? "edit" : "both");
const ratio = preference("width", "58"),
  width = ref(Number(ratio.get()) || 58);
function resize() {
  single.value = narrow.matches;
  mode.value = single.value ? "edit" : "both";
}
function adjust(v: number) {
  width.value = Math.max(38, Math.min(72, Math.round(v)));
  ratio.set(String(width.value));
}
function drag(e: PointerEvent) {
  if (!(e.currentTarget as HTMLElement).hasPointerCapture(e.pointerId)) return;
  const rect = split.value!.getBoundingClientRect();
  adjust(((e.clientX - rect.left) / rect.width) * 100);
}
function key(e: KeyboardEvent) {
  if (
    e.defaultPrevented ||
    document.querySelector("dialog[open]") ||
    e.isComposing
  )
    return;
  if (e.key === "Escape") mode.value = single.value ? "edit" : "both";
  if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === "s") {
    e.preventDefault();
    emit("save");
  }
}
onMounted(() => {
  narrow.addEventListener("change", resize);
  window.addEventListener("keydown", key);
});
onBeforeUnmount(() => {
  narrow.removeEventListener("change", resize);
  window.removeEventListener("keydown", key);
});
const line = ref(1),
  visible = ref(1),
  follow = ref(true),
  showChecks = ref(false);
const headings = computed(() => outline(p.text));
const current = computed(() =>
  headings.value.filter((h) => h.line <= line.value).at(-1),
);
const blocks = computed(() => positions(p.preview?.lines));
const active = computed(
  () => blocks.value.filter((t) => t.line <= visible.value).at(-1)?.key,
);
const section = computed(() => {
  const step = blocks.value.filter((t) => t.line <= line.value).at(-1)?.key;
  return step?.startsWith("steps-")
    ? "做法 / 第 " + (Number(step.slice(6)) + 1) + " 步"
    : current.value?.title || "正文";
});
const problems = computed(() =>
  p.preview && !pending.value ? checks(p.preview, p.duplicate) : [],
);
const count = computed(
  () =>
    p.preview?.content.ingredient_groups.reduce(
      (n, g) => n + g.items.length,
      0,
    ) ?? 0,
);
const pending = computed(
  () => !["预览已更新", "请检查正文"].includes(p.status),
);
let ignoreUntil = 0;
function position(n: number, cursor: boolean) {
  if (cursor) {
    line.value = n;
    follow.value = true;
    ignoreUntil = performance.now() + 180;
  } else if (!follow.value || performance.now() < ignoreUntil) return;
  visible.value = n;
}
function jump(n: number) {
  showChecks.value = false;
  if (mode.value === "preview") mode.value = single.value ? "edit" : "both";
  nextTick(() => editor.value?.go(n));
}
watch(
  () => p.sync,
  () => {
    follow.value = true;
    visible.value = line.value;
  },
);
defineExpose({ jump });
</script>
<template>
  <div v-if="single" class="edit-tabs">
    <button :aria-pressed="mode === 'edit'" @click="mode = 'edit'">编辑</button
    ><button :aria-pressed="mode === 'preview'" @click="mode = 'preview'">
      预览
    </button>
  </div>
  <div
    ref="split"
    class="split"
    :class="'mode-' + mode"
    :style="{ '--ratio': width + '%' }"
  >
    <MarkdownEditor
      v-show="mode !== 'preview'"
      ref="editor"
      :initial="text"
      :numbers="numbers"
      :issues="problems"
      :current="current?.line ?? 0"
      :expanded="mode === 'edit'"
      @change="(t, i, c) => emit('change', t, i, c)"
      @position="position"
      @save="emit('save')"
      @expand="mode = mode === 'both' ? 'edit' : 'both'"
    />
    <div
      v-if="mode === 'both'"
      class="divider"
      role="separator"
      tabindex="0"
      aria-label="调整分栏宽度"
      aria-orientation="vertical"
      :aria-valuenow="width"
      :aria-valuemin="38"
      :aria-valuemax="72"
      @keydown.left.prevent="adjust(width - 2)"
      @keydown.right.prevent="adjust(width + 2)"
      @dblclick="adjust(58)"
      @pointerdown="
        ($event.currentTarget as HTMLElement).setPointerCapture(
          $event.pointerId,
        )
      "
      @pointermove="drag"
    />
    <PhonePreview
      v-show="mode !== 'edit'"
      editing
      :fields="fields"
      :options="options"
      :preview="preview"
      :status="status"
      :active="sync ? active : undefined"
      :follow="follow"
      :sync="sync"
      :expanded="mode === 'preview'"
      @pause="follow = false"
      @sync="emit('sync')"
      @jump="jump"
      @expand="mode = mode === 'both' ? 'preview' : 'both'"
    />
  </div>
  <footer class="edit-status">
    <span>{{ section }}</span><span v-if="preview"
      >{{ count }} 种食材 · {{ preview.content.steps.length }} 个步骤<span
        v-if="preview.content.sources.length"
      >
        · {{ preview.content.sources.length }} 条参考资料</span
      ></span
    >
    <button
      :class="{ attention: problems.length || pending }"
      @click="
        anchor = $event.currentTarget as HTMLElement;
        showChecks = true;
      "
    >
      <template v-if="pending">{{ status }}</template>
      <template v-else-if="problems.length"
        ><TriangleAlert />{{ problems.length }} 项提示</template
      ><template v-else><CheckCircle2 />检查通过</template>
    </button>
  </footer>
  <Popup
    v-if="showChecks"
    title="菜谱检查"
    :anchor="anchor"
    @close="showChecks = false"
    ><strong>菜谱检查</strong>
    <p v-if="!problems.length">{{ pending ? status : "检查通过" }}</p>
    <button
      v-for="(issue, i) in problems"
      :key="i"
      @click="
        jump(issue.line ?? preview?.lines?.steps ?? text.split('\n').length)
      "
    >
      {{ issue.line ? "第 " + issue.line + " 行 · " : "" }}{{ issue.message }}
    </button></Popup
  >
</template>
