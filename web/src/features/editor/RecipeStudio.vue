<script setup lang="ts">
import { computed, onBeforeUnmount, onMounted, ref, watch } from "vue";
import {
  ArrowLeft,
  BookOpen,
  CheckCircle2,
  Tags,
  SlidersHorizontal,
  Plus,
  Save,
} from "@lucide/vue";
import Bowls from "../../BrandBowls.vue";
import { request, ApiError, type Profile } from "../account/api";
import type { Page, Dish, Summary, Preview } from "./types";
import ExchangePanel from "../exchange/ExchangePanel.vue";
import { Archive, Download, Upload } from "@lucide/vue";
const panel = ref<"import" | "export" | "archive">();
import PhonePreview from "./PhonePreview.vue";
import { defineAsyncComponent } from "vue";
const MarkdownEditor = defineAsyncComponent(
  () => import("./MarkdownEditor.vue"),
);
import example from "../../../../docs/design/recipe-example.md?raw";
import "./studio.css";
import "../library/organize.css";
import Library from "../library/Library.vue";
import Taxonomy from "../library/Taxonomy.vue";
import DishDrawer from "./DishDrawer.vue";
import { settings, type Settings } from "./settings";
import type { Options, Taxon } from "./types";
import { activeKey, listDrafts, persist, type Draft } from "./drafts";

const props = defineProps<{ profile: Profile }>();
const list = ref<Summary[]>([]),
  cursor = ref<string | null>(null);
const editing = ref(false),
  saving = ref(false),
  loading = ref(false);
const dish = ref<Dish>(),
  text = ref(""),
  saved = ref(""),
  error = ref(""),
  preview = ref<Preview>(),
  status = ref("");
const newer = ref<Dish>(),
  version = ref(0);
const options = ref<Options>({ categories: [], tags: [] }),
  organizing = ref(false),
  drawer = ref(false),
  locked = ref(false);
const filters = ref({
  q: "",
  category_id: "",
  tag_id: "",
  is_listed: "",
  has_steps: "",
});
const fields = ref(settings()),
  baseline = ref(settings());
const same = (a: Settings, b: Settings) =>
  JSON.stringify(a) === JSON.stringify(b);
const dirty = computed(
  () => text.value !== saved.value || !same(fields.value, baseline.value),
);
const scope = JSON.stringify([
  props.profile.household.instance_key,
  props.profile.member.id,
]);
const drafts = ref<Draft[]>([]),
  local = ref("");
let draftId = "",
  write = 0;
async function readDrafts() {
  try {
    drafts.value = await listDrafts(scope);
  } catch {
    error.value = "无法读取本机草稿，请检查浏览器存储权限";
  }
}
async function stash() {
  if (!editing.value) return;
  const n = ++write;
  const data = dirty.value
    ? {
        key: draftId,
        scope,
        rev: baseRev,
        dishId: dish.value?.id,
        text: text.value,
        fields: JSON.parse(JSON.stringify(fields.value)),
        time: Date.now(),
      }
    : undefined;
  local.value = data ? "正在暂存…" : "";
  try {
    await persist(draftId, data);
    if (n === write) local.value = data ? "本机已暂存" : "";
  } catch {
    if (n === write) local.value = "暂存失败，请复制正文";
  }
}
let baseRev: number | undefined;
function applySettings(value: Settings) {
  fields.value = value;
  drawer.value = false;
  stash();
}
async function discard(d: Draft) {
  if (confirm("确定删除这份本地草稿？")) {
    await persist(d.key);
    await readDrafts();
  }
}
async function resume(d: Draft) {
  try {
    const current = d.dishId
      ? await request<Dish>("dishes/" + d.dishId)
      : undefined;
    begin(current, d.text, d);
  } catch (e) {
    error.value = message(e);
  }
}
async function taxa() {
  try {
    const [categories, tags] = await Promise.all([
      request<Taxon[]>("categories"),
      request<Taxon[]>("tags"),
    ]);
    options.value = { categories, tags };
    if (
      filters.value.category_id !== "unassigned" &&
      !categories.some((c) => c.id === filters.value.category_id)
    )
      filters.value.category_id = "";
    if (!tags.some((t) => t.id === filters.value.tag_id))
      filters.value.tag_id = "";
  } catch (e) {
    error.value = message(e);
  }
}
function refresh() {
  load();
  taxa();
}
let generation = 0,
  filterTimer: ReturnType<typeof setTimeout>;
watch(
  filters,
  () => {
    clearTimeout(filterTimer);
    generation++;
    loading.value = true;
    filterTimer = setTimeout(() => load(), 230);
  },
  { deep: true },
);
const template =
  "# 菜名\n\n## 食材\n\n### 主料\n\n- \n\n## 备菜\n\n- \n\n## 做法\n\n1. ";
let timer: ReturnType<typeof setTimeout>;
let sequence = 0;
const message = (e: unknown) =>
  e instanceof Error ? e.message : "操作失败，请重试";
function schedule(value: string, immediate = false) {
  text.value = value;
  stash();
  const seq = ++sequence;
  clearTimeout(timer);
  status.value = "正在更新…";
  timer = setTimeout(
    async () => {
      try {
        const data = await request<Preview>(
          "recipe-previews",
          "POST",
          { markdown: value },
          props.profile.csrf_token,
        );
        if (seq !== sequence) return;
        preview.value = data;
        status.value = data.can_save ? "预览已更新" : "请检查正文";
      } catch (e) {
        if (seq === sequence) status.value = "预览未更新 · " + message(e);
      }
    },
    immediate ? 0 : 350,
  );
}
async function load(more = false) {
  loading.value = true;
  error.value = "";
  const token = ++generation;
  try {
    const params = new URLSearchParams();
    for (const [k, v] of Object.entries(filters.value)) if (v) params.set(k, v);
    if (more && cursor.value) params.set("cursor", cursor.value);
    const page = await request<Page>("dishes?" + params);
    if (token !== generation) return;
    list.value = more
      ? [
          ...new Map(
            [...list.value, ...page.items].map((i) => [i.id, i]),
          ).values(),
        ]
      : page.items;
    cursor.value = page.next_cursor;
  } catch (e) {
    if (token === generation) error.value = message(e);
  } finally {
    if (token === generation) loading.value = false;
  }
}
function begin(current?: Dish, initial = template, restore?: Draft) {
  dish.value = current;
  draftId = restore?.key || crypto.randomUUID();
  sessionStorage.setItem(activeKey, draftId);
  fields.value = restore?.fields ?? settings(current);
  baseline.value = settings(current);
  baseRev = restore?.rev ?? current?.rev;

  saved.value = current
    ? (current.recipe?.markdown ?? "# " + current.name)
    : "";
  preview.value = undefined;
  error.value = "";
  newer.value = undefined;
  version.value++;
  editing.value = true;
  if (restore && current && restore.rev !== current.rev) newer.value = current;
  schedule(restore ? restore.text : current ? saved.value : initial, true);
  taxa();
}
async function openDish(id: string) {
  loading.value = true;
  try {
    const draft = drafts.value.find((d) => d.dishId === id);
    if (draft && confirm("发现本地草稿，是否恢复？取消可查看已保存版本。"))
      await resume(draft);
    else begin(await request<Dish>("dishes/" + id));
  } catch (e) {
    error.value = message(e);
  } finally {
    loading.value = false;
  }
}
function back() {
  if (
    locked.value ||
    saving.value ||
    (editing.value &&
      dirty.value &&
      local.value !== "本机已暂存" &&
      !confirm("草稿尚未暂存，确定离开吗？"))
  )
    return;
  clearTimeout(timer);
  sequence++;
  sessionStorage.removeItem(activeKey);
  editing.value = false;
  organizing.value = false;
  newer.value = undefined;
  error.value = "";
  readDrafts();
  refresh();
}
async function save() {
  if (!dirty.value || saving.value || newer.value) return;
  saving.value = true;
  error.value = "";
  const markdown = text.value;
  const d = dish.value;
  const sent = fields.value;
  try {
    const result = await request<Dish>(
      d ? "dishes/" + d.id : "dishes",
      d ? "PUT" : "POST",
      { markdown, rev: d?.rev, ...sent },
      props.profile.csrf_token,
    );
    dish.value = result;
    saved.value = markdown;
    baseRev = result.rev;
    baseline.value = settings(result);
    if (same(fields.value, sent)) fields.value = settings(result);
    await stash();
  } catch (e) {
    error.value = message(e);
    if (e instanceof ApiError && e.code === "revision_conflict" && d) {
      try {
        newer.value = await request<Dish>("dishes/" + d.id);
      } catch {
        error.value += "，暂时无法读取最新版本";
      }
    }
  } finally {
    saving.value = false;
  }
}
function review(useLocal: boolean) {
  if (!newer.value) return;
  if (!useLocal) {
    if (confirm("放弃本页修改，载入服务器版本？")) {
      persist(draftId);
      begin(newer.value);
    }
    return;
  }
  if (
    !same(fields.value, settings(newer.value)) &&
    confirm("两份菜品设置不同，是否采用服务器的设置？取消将保留本地设置。")
  )
    fields.value = settings(newer.value);
  baseline.value = settings(newer.value);
  baseRev = newer.value.rev;
  dish.value = newer.value;
  saved.value = newer.value.recipe?.markdown ?? "# " + newer.value.name;
  error.value = "";
  newer.value = undefined;
  stash();
}
function guard(e: BeforeUnloadEvent) {
  if (editing.value && dirty.value && local.value !== "本机已暂存")
    e.preventDefault();
}
onMounted(async () => {
  refresh();
  if ("serviceWorker" in navigator)
    navigator.serviceWorker.register("/draft-worker.js").catch(() => {
      error.value = "离线恢复页不可用，联网后仍可恢复草稿";
    });
  const previous = sessionStorage.getItem(activeKey);
  await readDrafts();
  const active = drafts.value.find((d) => d.key === previous);
  if (active && !editing.value) await resume(active);
  else if (!editing.value) sessionStorage.removeItem(activeKey);
  window.addEventListener("beforeunload", guard);
});
onBeforeUnmount(() => {
  clearTimeout(filterTimer);
  sessionStorage.removeItem(activeKey);
  clearTimeout(timer);
  sequence++;
  window.removeEventListener("beforeunload", guard);
});
watch(editing, () => {
  window.scrollTo(0, 0);
});
</script>
<template>
  <div class="studio">
    <aside>
      <div class="logo">
        <Bowls />
        <div>Table for Two</div>
      </div>
      <div class="family">{{ profile.household.name }}</div>
      <button
        :class="{ nav: !organizing }"
        @click="back"
        :disabled="saving || locked"
      >
        <BookOpen />菜谱库
      </button>
      <button
        v-if="!editing"
        :class="{ nav: organizing }"
        :disabled="locked"
        @click="
          organizing = true;
          taxa();
        "
      >
        <Tags />分类与标签
      </button>
      <div class="account" :inert="editing && dirty"><slot /></div>
      <small v-if="editing && dirty">请先保存或退出编辑</small>
    </aside>
    <div class="workspace" :class="{ editing }">
      <header>
        <button
          v-if="editing"
          title="返回菜谱库"
          :disabled="saving"
          @click="back"
        >
          <ArrowLeft />
        </button>
        <h1>
          {{ organizing ? "分类与标签" : "菜谱库"
          }}<small v-if="!organizing && !editing"
            >{{ list.length }}{{ cursor ? "+" : "" }}</small
          ><span v-if="editing">
            / {{ preview?.name || dish?.name || "新菜谱" }}</span
          >
        </h1>
        <template v-if="editing">
          <small class="local" v-if="dirty" role="status">{{ local }}</small>
          <button @click="drawer = true" title="菜品设置">
            <SlidersHorizontal />菜品设置
          </button>
          <button v-if="dish" title="导入记录和原件" @click="panel = 'archive'">
            <Archive />导入记录
          </button>
          <span class="state" aria-live="polite"
            ><CheckCircle2 v-if="!dirty" />{{
              saving ? "保存中…" : dirty ? "未保存" : "已保存"
            }}</span
          >
          <button
            class="accent"
            @click="save"
            :disabled="saving || !dirty || !!newer"
          >
            <Save />保存
          </button>
        </template>
        <template v-else-if="!organizing"
          ><button
            class="bordered"
            :disabled="locked"
            @click="panel = 'import'"
          >
            <Upload />导入菜谱</button
          ><button
            class="bordered"
            :disabled="locked"
            @click="panel = 'export'"
          >
            <Download />导出菜谱
          </button>
          <button class="accent" @click="begin()" :disabled="loading || locked">
            <Plus />新建菜谱
          </button>
        </template>
      </header>
      <div v-if="error" role="alert" class="error">{{ error }}</div>
      <div v-if="newer" class="compare">
        <details open>
          <summary>查看服务器版本 · 第 {{ newer.rev }} 版</summary>
          <p>
            服务器设置 · {{ newer.category?.name || "未分类" }} ·
            {{ newer.tags.map((t) => t.name).join("、") || "无标签" }} ·
            {{ newer.is_listed ? "已上架" : "已下架" }} · {{ newer.flavor }}
            {{ newer.summary }}
          </p>
          <pre>{{ newer.recipe?.markdown || newer.name }}</pre>
        </details>
        <button @click="review(false)">载入服务器版本</button
        ><button @click="review(true)">已核对，继续编辑本地版本</button>
      </div>
      <Taxonomy
        v-if="organizing"
        :options="options"
        :csrf="profile.csrf_token"
        @refresh="refresh"
      />
      <div v-else-if="editing" class="split">
        <MarkdownEditor
          :key="version"
          :initial="text"
          @change="schedule"
          @save="save"
        />
        <PhonePreview
          :fields="fields"
          :options="options"
          :preview="preview"
          :status="status"
        />
      </div>
      <template v-else>
        <div v-if="drafts.length" class="recover">
          <div class="line" v-for="d in drafts" :key="d.key">
            <strong
              >本机草稿 ·
              {{
                d.text.split("\n")[0].replace(/^# +/, "").slice(0, 45) ||
                "未命名"
              }}</strong
            >
            <small>{{ new Date(d.time).toLocaleString() }}</small>
            <button :disabled="locked" @click="resume(d)">恢复草稿</button
            ><button @click="discard(d)">删除草稿</button>
          </div>
        </div>
        <Library
          :list="list"
          :options="options"
          :loading="loading"
          :csrf="profile.csrf_token"
          :more="!!cursor"
          v-model="filters"
          @open="openDish"
          @lock="locked = $event"
          @more="load(true)"
          @refresh="load()"
          @example="begin(undefined, example)"
        />
      </template>
    </div>
    <DishDrawer
      v-if="drawer"
      :name="preview?.name || ''"
      :options="options"
      :csrf="profile.csrf_token"
      :initial="fields"
      @apply="applySettings"
      @cancel="drawer = false"
    />
    <ExchangePanel
      v-if="panel"
      :mode="panel"
      :dish="dish"
      :csrf="profile.csrf_token"
      @close="panel = undefined"
      @changed="refresh"
    />
  </div>
</template>
