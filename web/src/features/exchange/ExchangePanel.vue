<script setup lang="ts">
import { ref, computed, onMounted } from "vue";
import {
  Upload,
  Download,
  Plus,
  X,
  Info,
  CheckCircle2,
  ArrowRight,
} from "@lucide/vue";
import Bowls from "../../BrandBowls.vue";
import { template } from "../editor/document";
import ReviewDish from "./ReviewDish.vue";
import {
  inspect,
  allowed,
  commit,
  status,
  conflict,
  labels,
  type Row,
} from "./review";
import type { Source } from "./package";
const props = defineProps<{ csrf: string }>();
const emit = defineEmits<{ close: []; changed: []; view: [string[]] }>();
const root = ref<HTMLDialogElement>(),
  input = ref<HTMLInputElement>();
const rows = ref<Row[]>([]),
  active = ref(0),
  filter = ref(0),
  busy = ref(false),
  error = ref(""),
  progress = ref(""),
  over = ref(false),
  guide = ref(false),
  stage = ref("review");
let seq = 0;
const step = ref(0),
  total = ref(0);
const current = computed(() => rows.value.find((r) => r.id === active.value));
const states = computed(
  () =>
    new Map(
      rows.value.map((r) => [
        r.id,
        status(
          r,
          rows.value.some((o) => conflict(r, o)),
        ),
      ]),
    ),
);
function state(r: Row) {
  return states.value.get(r.id)!;
}
function list(index: number) {
  return rows.value.filter((r) => !index || state(r)[0] === index);
}
const visible = computed(() => list(filter.value));
const chosen = computed(() =>
  rows.value.filter((r) => r.selected && allowed(r)),
);
const updates = computed(() => chosen.value.filter((r) => r.existing));
const overlap = computed(() =>
  chosen.value.some((r) => chosen.value.some((o) => conflict(r, o))),
);
const successful = computed(() =>
  rows.value.flatMap((r) => (r.dishId ? [r.dishId] : [])),
);
const failed = computed(() => rows.value.filter((r) => r.error));
const all = computed(
  () => list(1).length > 0 && list(1).every((r) => r.selected),
);
function selectFilter(i: number) {
  filter.value = i;
  active.value = visible.value[0]?.id || 0;
}
function remove(r: Row) {
  rows.value = rows.value.filter((o) => o !== r);
  error.value = "";
  if (!visible.value.length) selectFilter(0);
  else if (active.value === r.id) active.value = visible.value[0].id;
}
function selectAll() {
  const value = !all.value;
  list(1).forEach((r) => (r.selected = value));
}
function toggle(r: Row) {
  r.selected = !r.selected;
  active.value = r.id;
}
function reset() {
  rows.value = [];
  stage.value = "review";
  error.value = "";
  selectFilter(0);
}
function filesChanged() {
  const files = Array.from(input.value!.files ?? []);
  input.value!.value = "";
  add(files);
}
async function add(files: File[]) {
  over.value = false;
  if (!files.length || busy.value || stage.value !== "review") return;
  busy.value = true;
  error.value = "";
  const start = rows.value.length;
  const weight = (s: Source) =>
    s.file.size + Object.values(s.images ?? {}).reduce((n, b) => n + b.size, 0);
  let used = rows.value.reduce((n, r) => n + weight(r), 0);
  try {
    for (const file of files) {
      if (rows.value.length === 100) {
        error.value = "每批最多 100 份，剩余文件请分批导入";
        break;
      }
      let sources: Source[];
      try {
        progress.value = "正在读取 " + file.name;
        sources = /\.zip$/i.test(file.name)
          ? await (await import("./package")).unpack(file)
          : [{ file }];
      } catch (e) {
        sources = [{ file, invalid: (e as Error).message }];
      }
      if (sources.length + rows.value.length > 100) {
        error.value = "每批最多 100 份，未添加 " + file.name;
        continue;
      }
      const bytes = sources.reduce((n, r) => n + weight(r), 0);
      if (used + bytes > 128 * 1024 ** 2) {
        error.value = "单批内容最多 128 MiB，请分批导入。未添加 " + file.name;
        continue;
      }
      used += bytes;
      rows.value.push(
        ...sources.map((source) => ({
          ...source,
          id: ++seq,
          name: "",
          selected: false,
          error: "",
          fields: [],
          copy: false,
          restore: false,
          raw: "",
          without: false,
        })),
      );
    }
    filter.value = 0;
    active.value = rows.value[start]?.id ?? active.value;
    for (let i = start; i < rows.value.length; i++) {
      progress.value = "正在核对 " + (i + 1) + " / " + rows.value.length;
      await inspect(rows.value[i], props.csrf);
    }
    rows.value.forEach((r, i) => {
      if (i >= start || state(r)[1] === "批内重复")
        r.selected = state(r)[0] === 1;
    });
  } finally {
    busy.value = false;
    progress.value = "";
  }
}
async function rename(name: string, copy: boolean) {
  const r = current.value;
  if (!r || busy.value) return;
  busy.value = true;
  filter.value = 0;
  r.copy = copy;
  try {
    await inspect(r, props.csrf, name);
    r.selected = state(r)[0] === 1;
  } finally {
    busy.value = false;
  }
}
async function submit() {
  if (busy.value || overlap.value || !chosen.value.length) return;
  if (updates.value.length && stage.value !== "confirm") {
    stage.value = "confirm";
    return;
  }
  const batch = chosen.value;
  total.value = batch.length;
  step.value = 0;
  stage.value = "progress";
  busy.value = true;
  error.value = "";
  try {
    for (const [i, r] of batch.entries()) {
      progress.value =
        "正在导入 " + (i + 1) + " / " + batch.length + " · " + r.name;
      try {
        await commit(r, props.csrf);
      } catch (e) {
        r.error = (e as Error).message;
      }
      r.selected = false;
      step.value = i + 1;
    }
    emit("changed");
    stage.value = "result";
  } finally {
    busy.value = false;
    progress.value = "";
  }
}
function review(r?: Row) {
  stage.value = "review";
  selectFilter(0);
  if (r) active.value = r.id;
}
onMounted(() => root.value!.showModal());
</script>
<template>
  <dialog
    ref="root"
    class="x-dialog"
    :class="{ 'x-wide': rows.length && stage === 'review' }"
    aria-label="导入菜谱"
    @cancel.prevent="!busy && emit('close')"
    @dragover.prevent="over = true"
    @dragleave.self="over = false"
    @drop.prevent="add(Array.from($event.dataTransfer?.files ?? []))"
  >
    <div class="x-head">
      <h2>
        {{
          stage === "confirm"
            ? "确认更新已有菜谱？"
            : stage === "result"
              ? "导入结果"
              : "导入菜谱"
        }}
      </h2>
      <template v-if="rows.length && stage === 'review'"
        ><span>共 {{ rows.length }} 份</span
        ><button class="bordered" :disabled="busy" @click="input?.click()">
          <Plus />添加文件
        </button></template
      >
      <button aria-label="关闭" :disabled="busy" @click="emit('close')">
        <X />
      </button>
    </div>
    <input
      ref="input"
      hidden
      type="file"
      multiple
      accept=".md,.markdown,.zip"
      @change="filesChanged"
    />
    <p v-if="error" role="alert">{{ error }}</p>
    <div v-if="stage === 'result'" class="x-result x-scroll">
      <CheckCircle2 />
      <h2>{{ failed.length ? "部分菜谱需要重新核对" : "菜谱导入完成" }}</h2>
      <p>
        新建 {{ rows.filter((r) => r.done === "已新建").length }} · 更新
        {{ rows.filter((r) => r.done === "已更新").length }} · 跳过
        {{ rows.length - successful.length - failed.length }} · 失败
        {{ failed.length }}
      </p>
      <p v-for="r in failed" :key="r.id">{{ r.file.name }} · {{ r.error }}</p>
      <div class="x-line">
        <button @click="reset">继续导入</button
        ><button @click="review(failed[0])">
          {{ failed.length ? "重新核对" : "查看明细" }}
        </button>
        <button
          v-if="successful.length"
          class="bordered"
          @click="emit('view', successful)"
        >
          查看本次导入</button
        ><button class="accent" @click="emit('close')">完成</button>
      </div>
    </div>
    <div v-else-if="stage === 'confirm'" class="x-scroll">
      <p>
        新建 {{ chosen.length - updates.length }} 份，更新
        {{ updates.length }} 份。确认替换以下菜谱的正文和勾选的信息？
      </p>
      <p v-for="r in updates" :key="r.id">· {{ r.existing?.name }}</p>
      <small>保留已有食记、收藏和餐次记录。缺少步骤的文件不会覆盖正文。</small>
      <div class="x-line">
        <button @click="stage = 'review'">返回核对</button
        ><button class="accent" @click="submit">确认导入</button>
      </div>
    </div>
    <div v-else-if="stage === 'progress'" class="x-result">
      <p>{{ progress }}</p>
      <progress :max="total" :value="step" />
    </div>
    <template v-else-if="!rows.length">
      <div class="x-scroll">
        <div class="x-drop" :class="{ over }" @click="!busy && input?.click()">
          <div class="x-folder"><Bowls /></div>
          <h2>将菜谱文件拖到这里</h2>
          <p>支持 Markdown 文件和 ZIP 菜谱包</p>
          <button class="accent" :disabled="busy">
            <Upload />{{ progress || "选择文件" }}
          </button>
        </div>
        <p class="x-line"><Info />导入前可预览核对，已有菜谱不会自动覆盖。</p>
        <p v-if="guide">
          使用 UTF-8 编码，每份 Markdown 最多 1
          MiB。使用一级标题填写菜名，做法用有序列表。每批最多 100 份，ZIP
          解压后最多 128 MiB。新菜默认下架。
        </p>
      </div>
      <div class="x-foot">
        <a
          download="菜谱模板.md"
          :href="
            'data:text/markdown;charset=utf-8,' + encodeURIComponent(template)
          "
          ><Download />下载 Markdown 模板</a
        ><button @click="guide = !guide">
          {{ guide ? "收起格式说明" : "查看格式说明" }}<ArrowRight />
        </button>
      </div>
    </template>
    <template v-else>
      <div class="x-tabs" :inert="busy">
        <template v-for="(label, i) in labels" :key="i"
          ><button
            v-if="i !== 5 || list(i).length"
            :aria-pressed="i === filter"
            :disabled="!list(i).length"
            @click="selectFilter(i)"
          >
            <i v-if="i" :data-type="i" />{{ label }} {{ list(i).length }}
          </button></template
        >
      </div>
      <div class="x-split" :inert="busy">
        <div class="x-files">
          <label class="x-all"
            ><input
              type="checkbox"
              :checked="all"
              :indeterminate="!all && list(1).some((r) => r.selected)"
              :disabled="!list(1).length"
              @change="selectAll"
            />全选可导入项</label
          >
          <div
            class="x-file"
            v-for="r in visible"
            :key="r.id"
            :class="{ active: active === r.id }"
          >
            <input
              type="checkbox"
              :aria-label="'选择 ' + r.file.name"
              :checked="r.selected"
              :disabled="!allowed(r)"
              @change="toggle(r)"
            />
            <button @click="active = r.id">
              <span
                >{{ r.name || r.file.name
                }}<small>{{ r.file.name }}</small></span
              ><span class="x-badge" :data-type="state(r)[0]">{{
                state(r)[1]
              }}</span>
            </button>
            <button
              v-if="!r.done"
              class="x-remove"
              :aria-label="'移除 ' + r.file.name"
              @click="remove(r)"
            >
              <X />
            </button>
          </div>
        </div>
        <ReviewDish
          v-if="current"
          :key="current.id"
          :model-value="current"
          :busy="busy"
          :state="state(current)"
          @rename="rename"
          @retry="rename(current.name, current.copy)"
        />
      </div>
      <div class="x-foot">
        <div>
          {{
            progress ||
            "已选 " +
              chosen.length +
              " 份 · 新建 " +
              (chosen.length - updates.length) +
              " · 更新 " +
              updates.length
          }}<small v-if="overlap" role="alert">请先处理批内重复项</small>
        </div>
        <button class="bordered" :disabled="busy" @click="emit('close')">
          取消</button
        ><button
          class="accent"
          :disabled="busy || overlap || !chosen.length"
          @click="submit"
        >
          导入 {{ chosen.length }} 份
        </button>
      </div>
    </template>
  </dialog>
</template>
