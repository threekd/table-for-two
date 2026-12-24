<script setup lang="ts">
import { ref, computed, onMounted } from "vue";
import { Upload, Download, X, FileText, CheckCircle2 } from "@lucide/vue";
import { request, checkInstance, expired } from "../account/api";
import PhonePreview from "../editor/PhonePreview.vue";
import type { Dish, Page, Preview, Summary } from "../editor/types";
type History = { raw: string; date_text: string | null };
type RecordInfo = {
  id: string;
  filename: string;
  created_at: string;
  metadata: Record<string, unknown>;
  history: History[];
};
type Info = {
  kind: "template" | "invalid" | "dish_only" | "recipe";
  preview: Preview | null;
  suggested_name: string | null;
  metadata: Record<string, unknown>;
  history: History[];
  content_digest: string;
  parser_version: string;
  matches: { dish: Summary; reasons: string[] }[];
  issues: Preview["issues"];
};
type Row = {
  file: File;
  info?: Info;
  name: string;
  selected: boolean;
  error: string;
  done: string;
  original?: string;
  existing?: string;
};
const props = defineProps<{
  mode: "import" | "export" | "archive";
  csrf: string;
  dish?: Dish;
}>();
const emit = defineEmits<{ close: []; changed: [] }>();
const dialog = ref<HTMLDialogElement>(),
  input = ref<HTMLInputElement>();
const busy = ref(false),
  error = ref(""),
  progress = ref("");
const rows = ref<Row[]>([]),
  index = ref(0),
  current = computed(() => rows.value[index.value]);
const chosen = computed(() =>
  rows.value.filter((r) => r.selected && allowed(r)),
);
const records = ref<RecordInfo[]>([]),
  cursor = ref<string | null>(null);
const items = ref<Summary[]>([]),
  selected = ref<string[]>([]);
const message = (e: unknown) => (e instanceof Error ? e.message : "请重试");
const duplicate = (p: Info) =>
  p.matches.length === 1 && p.matches[0].reasons.includes("digest");
function allowed(r: Row) {
  const p = r.info;
  return (
    !!p &&
    !r.done &&
    !r.error &&
    (p.kind === "recipe" || p.kind === "dish_only") &&
    p.matches.length < 2 &&
    !duplicate(p) &&
    r.name === p.suggested_name
  );
}
function conflicts(r: Row) {
  const p = r.info;
  if (!p || !allowed(r)) return [];
  const normalized = (s: string) => s.normalize("NFKC").trim().toLowerCase();
  return rows.value.filter((other) => {
    const q = other.info;
    return (
      other !== r &&
      q &&
      allowed(other) &&
      (q.content_digest === p.content_digest ||
        normalized(other.name) === normalized(r.name) ||
        (p.metadata.permalink &&
          String(p.metadata.permalink).trim() ===
            String(q.metadata.permalink ?? "").trim()) ||
        (p.matches.length && p.matches[0].dish.id === q.matches[0]?.dish.id))
    );
  });
}
const overlapping = computed(() =>
  chosen.value.some((r) => conflicts(r).some((o) => o.selected)),
);
function normal(r: Row) {
  return (
    allowed(r) &&
    r.info?.kind === "recipe" &&
    !r.info.matches.length &&
    !r.info.issues.length &&
    !conflicts(r).length
  );
}
function label(r: Row) {
  const p = r.info;
  if (r.done) return r.done;
  if (r.error) return "失败 · 可重试";
  if (!p) return "等待预览";
  if (p.kind === "invalid") return "格式有误";
  if (p.kind === "template") return "模板 · 跳过";
  if (p.matches.length > 1) return "匹配冲突";
  if (duplicate(p)) return "已归档 · 跳过";
  if (r.name !== p.suggested_name) return "请重新预览";
  if (conflicts(r).length) return "批内重复";
  if (p.matches.length) return r.selected ? "确认更新" : "已存在 · 跳过";
  if (p.kind === "dish_only") return "待补充";
  return p.issues.length ? "请核对" : "可新建";
}
async function run(job: () => Promise<void>) {
  if (busy.value) return;
  busy.value = true;
  error.value = "";
  try {
    await job();
  } catch (e) {
    error.value = message(e);
  } finally {
    busy.value = false;
    progress.value = "";
  }
}
async function inspect(row: Row) {
  row.error = "";
  row.selected = false;
  row.info = undefined;
  row.existing = undefined;
  try {
    const data = new FormData();
    data.append("file", row.file);
    if (row.name.trim()) data.append("confirmed_name", row.name.trim());
    const p = await request<Info>(
      "dish-imports/preview",
      "POST",
      data,
      props.csrf,
    );
    row.info = p;
    row.name = p.suggested_name || row.name;
  } catch (e) {
    row.error = message(e);
  }
}
function filesChanged() {
  const files = Array.from(input.value?.files || []);
  if (!files.length) return;
  input.value!.value = "";
  const start = rows.value.length;
  rows.value.push(
    ...files.map((file) => ({
      file,
      name: "",
      selected: false,
      error: "",
      done: "",
    })),
  );
  index.value = start;
  run(async () => {
    for (let i = start; i < rows.value.length; i++) {
      progress.value = "正在预览 " + (i + 1) + " / " + rows.value.length;
      await inspect(rows.value[i]);
    }
  });
}
async function showExisting(r: Row) {
  const d = await request<Dish>("dishes/" + r.info!.matches[0].dish.id);
  if (d.rev !== r.info!.matches[0].dish.rev) {
    r.error = "菜谱已更新，请重新预览";
    r.selected = false;
    return;
  }
  r.existing = d.recipe?.markdown || "# " + d.name;
}
async function commit() {
  if (overlapping.value) return;
  const batch = chosen.value;
  const updates = batch.filter((r) => r.info!.matches.length);
  if (
    updates.length &&
    !confirm(
      "将更新以下菜品，已有做法可能被替换。确认已核对？\n" +
        updates
          .map((r) => r.info!.matches[0].dish.name + " → " + r.name)
          .join("\n"),
    )
  )
    return;
  for (const [i, r] of batch.entries()) {
    progress.value = "正在导入 " + (i + 1) + " / " + batch.length;
    const p = r.info!,
      target = p.matches[0]?.dish;
    const data = new FormData();
    data.append("file", r.file);
    data.append(
      "decision",
      JSON.stringify({
        content_digest: p.content_digest,
        parser_version: p.parser_version,
        confirmed_name: r.name,
        action: target
          ? "update"
          : p.kind === "dish_only"
            ? "create_dish_only"
            : "create",
        target_id: target?.id,
        rev: target?.rev,
        matched_ids: p.matches.map((m) => m.dish.id),
      }),
    );
    try {
      const result = await request<{
        outcome: "created" | "skipped" | "updated";
      }>("dish-imports/commit", "POST", data, props.csrf);
      r.done = { created: "已新建", skipped: "已跳过", updated: "已更新" }[
        result.outcome
      ];
    } catch (e) {
      r.error = message(e);
    }
    r.selected = false;
  }
  emit("changed");
  const failed = rows.value.findIndex((r) => r.error);
  if (failed >= 0) index.value = failed;
}
async function fetchRecords() {
  const page = await request<{
    items: RecordInfo[];
    next_cursor: string | null;
  }>(
    "dishes/" +
      props.dish!.id +
      "/imports" +
      (cursor.value ? "?cursor=" + cursor.value : ""),
  );
  records.value.push(...page.items);
  cursor.value = page.next_cursor;
}
async function catalog() {
  items.value = [];
  selected.value = [];
  let next: string | null = null;
  do {
    const page: Page = await request<Page>(
      "dishes?limit=100" + (next ? "&cursor=" + encodeURIComponent(next) : ""),
    );
    items.value.push(...page.items);
    next = page.next_cursor;
  } while (next);
}
async function download() {
  await checkInstance();
  const res = await fetch("/api/v1/dish-exports", {
    redirect: "error",
    cache: "no-store",
    method: "POST",
    headers: { "Content-Type": "application/json", "X-CSRF-Token": props.csrf },
    body: JSON.stringify({ dish_ids: selected.value, format: "markdown" }),
    signal: AbortSignal.timeout(60000),
  });
  if (res.status === 401) expired.dispatchEvent(new Event("expired"));
  if (!res.ok) throw Error((await res.json()).message || "下载失败");
  const a = document.createElement("a");
  a.href = URL.createObjectURL(await res.blob());
  a.download = decodeURIComponent(
    res.headers.get("Content-Disposition")?.split("''")[1] ||
      "table-for-two.zip",
  );
  a.click();
  setTimeout(() => URL.revokeObjectURL(a.href), 30000);
}
onMounted(() => {
  dialog.value!.showModal();
  if (props.mode === "archive") run(fetchRecords);
  if (props.mode === "export") run(catalog);
});
</script>
<template>
  <dialog
    class="exchange"
    ref="dialog"
    aria-labelledby="exchange-title"
    @cancel.prevent="!busy && emit('close')"
  >
    <header>
      <h1 id="exchange-title">
        {{
          { import: "导入菜谱", export: "导出菜谱", archive: "导入记录" }[mode]
        }}
      </h1>
      <button :disabled="busy" aria-label="关闭" @click="emit('close')">
        <X />
      </button>
    </header>
    <div class="error" role="alert" v-if="error">
      {{ error }}
      <button
        v-if="mode !== 'import'"
        @click="run(mode === 'export' ? catalog : fetchRecords)"
      >
        重试
      </button>
    </div>
    <template v-if="mode === 'import'">
      <input
        hidden
        ref="input"
        type="file"
        multiple
        accept=".md,.markdown"
        @change="filesChanged"
      />
      <div v-if="!rows.length" class="drop">
        <FileText />
        <h2>把旧菜谱带到餐桌</h2>
        <p>
          可多选 Markdown 文件，每份最多 1 MiB。预览后确认导入，原件会一并保存。
        </p>
        <button class="accent" @click="input?.click()">
          <Upload />选择文件
        </button>
      </div>
      <template v-else>
        <div class="batch">
          <div class="file-list">
            <div class="actions">
              <button :disabled="busy" @click="input?.click()">
                <Upload />添加文件</button
              ><button
                :disabled="busy"
                @click="rows.forEach((r) => (r.selected ||= normal(r)))"
              >
                勾选无冲突新菜
              </button>
            </div>
            <div
              v-for="(r, i) in rows"
              :key="i"
              class="file"
              :class="{ active: index === i }"
            >
              <CheckCircle2 v-if="r.done" /><input
                v-else
                type="checkbox"
                :aria-label="'选择 ' + r.file.name"
                :disabled="busy || !allowed(r) || !!r.info?.matches.length"
                v-model="r.selected"
              />
              <button @click="index = i">
                <span>{{ r.file.name }}</span><small>{{ label(r) }}</small>
              </button>
            </div>
          </div>
          <div class="review" :key="index">
            <div class="inspector">
              <strong>{{ current.file.name }}</strong>
              <div class="error" v-if="current.error">{{ current.error }}</div>
              <div
                class="actions"
                v-if="!current.done && current.info?.kind !== 'template'"
              >
                <input
                  v-model="current.name"
                  aria-label="导入菜名"
                  placeholder="菜名"
                  maxlength="100"
                  :disabled="busy"
                  @input="current.selected = false"
                />
                <button :disabled="busy" @click="run(() => inspect(current))">
                  重新预览
                </button>
              </div>
              <template v-if="current.info">
                <div v-if="conflicts(current).length" class="warning">
                  和本批的
                  {{
                    conflicts(current)
                      .map((r) => r.file.name)
                      .join("、")
                  }}
                  重复。请选择一份，或修改菜名后重新预览。
                </div>
                <p v-if="current.info.kind === 'template'">
                  目录模板自动跳过。
                </p>
                <p v-if="current.info.metadata.tags">
                  标签 · {{ [current.info.metadata.tags].flat().join("、") }}
                </p>
                <div
                  class="warning"
                  v-for="(issue, i) in current.info.issues"
                  :key="i"
                >
                  {{ issue.line ? "第 " + issue.line + " 行 · " : ""
                  }}{{ issue.message }}
                </div>
                <div
                  v-if="current.info.matches.length && !current.done"
                  class="warning"
                >
                  <div v-for="m in current.info.matches" :key="m.dish.id">
                    {{ m.dish.name }} ·
                    {{
                      m.reasons
                        .map(
                          (v) =>
                            ({
                              name: "同名",
                              permalink: "永久链接相同",
                              digest: "原件相同",
                            })[v],
                        )
                        .join("、")
                    }}
                  </div>
                  <p v-if="current.info.matches.length > 1">
                    匹配到多道菜，请先核对菜名与永久链接。
                  </p>
                  <p v-else-if="duplicate(current.info)">
                    此原件已导入，将保留库中最新修改。
                  </p>
                  <template v-else>
                    <button
                      :disabled="busy"
                      @click="run(() => showExisting(current))"
                    >
                      对照已保存正文
                    </button>
                    <pre v-if="current.existing">{{ current.existing }}</pre>
                    <label
                      ><input
                        type="checkbox"
                        v-model="current.selected"
                        :disabled="busy || !allowed(current)"
                      />{{
                        current.info.kind === "dish_only"
                          ? "保留原正文，追加归档和标签"
                          : "确认更新这道菜，替换已保存正文"
                      }}</label
                    >
                  </template>
                </div>
                <label v-else-if="allowed(current)"
                  ><input
                    type="checkbox"
                    v-model="current.selected"
                    :disabled="busy"
                  />{{
                    current.info.kind === "dish_only"
                      ? "保留为待补菜品"
                      : "新建这道菜"
                  }}</label
                >
                <details v-if="current.info.history.length">
                  <summary>
                    历史笔记 · {{ current.info.history.length }}
                  </summary>
                  <pre v-for="(h, i) in current.info.history" :key="i">{{
                    h.raw
                  }}</pre>
                </details>
                <details v-if="Object.keys(current.info.metadata).length">
                  <summary>旧版元数据</summary>
                  <pre>{{ current.info.metadata }}</pre>
                </details>
              </template>
              <button
                v-if="!current.original"
                :disabled="busy || current.file.size > 1048576"
                @click="
                  run(async () => {
                    const row = current;
                    row.original = await row.file.text();
                  })
                "
              >
                查看原文
              </button>
              <details v-else open>
                <summary>原文</summary>
                <pre>{{ current.original }}</pre>
              </details>
            </div>
            <PhonePreview
              v-if="current.info?.preview"
              :preview="{ ...current.info.preview, issues: [] }"
              status="转换后的菜谱"
            />
          </div>
        </div>
        <footer>
          <span aria-live="polite">{{
            (overlapping ? "本批有重复选择，请每组只选一份" : "") ||
            progress ||
            "共 " +
              rows.length +
              " 份 · 已处理 " +
              rows.filter((r) => r.done).length +
              " 份 · 失败 " +
              rows.filter((r) => r.error || r.info?.kind === "invalid").length +
              " 份"
          }}</span>
          <button
            @click="rows.forEach((r) => (r.selected = false))"
            :disabled="busy"
          >
            取消选择
          </button>
          <button
            class="accent"
            :disabled="busy || !chosen.length || overlapping"
            @click="run(commit)"
          >
            确认导入 {{ chosen.length }} 份
          </button>
        </footer>
      </template>
    </template>
    <template v-if="mode === 'export'">
      <div class="scroll">
        <p>
          导出最新保存的正文。单份为 Markdown，多份打包为
          ZIP。标签、历史和原件不包含在内。每次最多 100 份。
        </p>
        <button
          :disabled="busy"
          @click="
            selected = selected.length
              ? []
              : items.slice(0, 100).map((d) => d.id)
          "
        >
          {{
            selected.length
              ? "取消选择"
              : items.length > 100
                ? "选择前 100 份"
                : "全选"
          }}
        </button>
        <label class="pick" v-for="d in items" :key="d.id"
          ><input
            type="checkbox"
            v-model="selected"
            :value="d.id"
            :disabled="
              busy || (selected.length >= 100 && !selected.includes(d.id))
            "
          />{{ d.name }}<small v-if="!d.has_steps">待补充</small></label
        >
      </div>
      <footer>
        <span>已选 {{ selected.length }} 份</span
        ><button
          class="accent"
          :disabled="busy || !selected.length"
          @click="run(download)"
        >
          <Download />{{ selected.length > 1 ? "下载 ZIP" : "下载 Markdown" }}
        </button>
      </footer>
    </template>
    <div v-if="mode === 'archive'" class="scroll">
      <h2>{{ dish?.name }}</h2>
      <p v-if="!records.length && !busy && !error">还没有导入记录。</p>
      <div class="record" v-for="r in records" :key="r.id">
        <strong>{{ r.filename }}</strong>
        <p>{{ new Date(r.created_at).toLocaleString() }}</p>
        <a
          :href="
            '/api/v1/dishes/' + dish?.id + '/imports/' + r.id + '/original'
          "
          download
          >下载原件</a
        >
        <pre v-for="(h, i) in r.history" :key="i">{{ h.raw }}</pre>
        <details>
          <summary>旧版元数据</summary>
          <pre>{{ r.metadata }}</pre>
        </details>
      </div>
      <button v-if="cursor" :disabled="busy" @click="run(fetchRecords)">
        加载更多
      </button>
    </div>
  </dialog>
</template>
<style scoped>
.exchange {
  padding: 0;
  border: 0;
  border-radius: 18px;
  width: min(1020px, 95vw);
  max-height: 90svh;
  color: inherit;
  overflow: auto;
}
.exchange[open] {
  display: flex;
  flex-direction: column;
}
.exchange::backdrop {
  background: #30251b66;
}
.exchange header,
footer {
  flex: none;
}
.drop {
  text-align: center;
  padding: 72px 24px;
  background: #fffcf7;
}
.drop > svg {
  color: var(--rust);
  width: 44px;
  height: 44px;
}
.drop p,
.scroll p {
  margin: 10px 0 24px;
  color: #726453;
}
.batch {
  display: grid;
  grid-template-columns: 36% minmax(0, 1fr);
  min-height: 0;
  height: 68svh;
}
.file-list,
.review,
.scroll {
  overflow: auto;
  overscroll-behavior: contain;
}
.file-list {
  background: #fdf9f3;
  border-right: 1px solid var(--line);
  padding: 10px;
}
.file,
.actions,
.pick,
footer {
  display: flex;
  gap: 10px;
  align-items: center;
}
.file,
.actions {
  padding: 6px 10px;
}
.actions {
  flex-wrap: wrap;
  padding-inline: 0;
}
.actions button {
  background: white;
  border: 1px solid var(--line);
}
.file {
  border-radius: 10px;
  margin: 4px 0;
}
.file button {
  min-width: 0;
  flex: 1;
  justify-content: space-between;
  text-align: left;
  overflow-wrap: anywhere;
}
.file.active {
  background: #fbe5d4;
  color: #973913;
}
.file small,
.pick small {
  flex-shrink: 0;
  color: #765844;
}
.file svg {
  color: #527c43;
}
input[type="checkbox"] {
  accent-color: var(--rust);
  width: 16px;
  height: 16px;
  flex: none;
  margin: 0 6px 0 0;
}
input:not([type]) {
  font: inherit;
  border: 1px solid var(--line);
  border-radius: 8px;
  padding: 9px;
  min-width: 0;
  max-width: 100%;
}
.inspector,
.scroll {
  padding: 22px;
  overflow-wrap: anywhere;
}
.inspector {
  font-size: 14px;
  line-height: 1.8;
}
.inspector label {
  display: block;
  font-weight: 600;
  margin: 8px 0;
}
.inspector .warning {
  padding: 8px 12px;
  border-radius: 8px;
  margin: 4px 0;
}
.inspector :deep(p) {
  margin: 4px 0;
}
details {
  margin: 10px 0;
}
summary {
  cursor: pointer;
}
pre {
  white-space: pre-wrap;
  overflow-wrap: anywhere;
  font: 14px/1.7 monospace;
  padding: 14px;
  background: #f9f6f0;
  border-radius: 10px;
}
footer {
  padding: 14px 22px;
  border-top: 1px solid var(--line);
  flex-wrap: wrap;
}
footer span {
  margin-right: auto;
  font-size: 14px;
  color: #766553;
}
.pick,
.record {
  padding: 16px 0;
  border-top: 1px solid var(--line);
}
.record a {
  color: var(--rust);
}
@media (max-width: 760px) {
  .batch {
    grid-template-columns: 1fr;
    grid-template-rows: 32% 68%;
  }
  .exchange header {
    min-height: 50px;
  }
  .file-list {
    padding: 4px;
  }
  footer {
    padding: 8px;
  }
}
</style>
