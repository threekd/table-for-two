<script setup lang="ts">
import {
  computed,
  onBeforeUnmount,
  onMounted,
  ref,
  watch,
  watchEffect,
} from "vue";
import { template, preference } from "./document";
import StudioBar from "./StudioBar.vue";
import EditorDesk from "./EditorDesk.vue";
import Popup from "../library/Popup.vue";
import { key } from "../library/catalog";

import { slots, type SavedPhotos, type Slot } from "./images/image";
import { request, ApiError, uploadPhoto, type Profile } from "../account/api";
import type { Page, Dish, Summary, Preview } from "./types";
import ImportHistory from "../exchange/ImportHistory.vue";

const panel = ref<"archive">();
import example from "../../../../docs/design/recipe-example.md?raw";
import "./studio.css";
import "../library/organize.css";
import Library from "../library/Library.vue";
import "../library/library.css";
import "./desk.css";
import DishDrawer from "./DishDrawer.vue";
import { settings, type Settings } from "./settings";
import type { Options, Taxon } from "./types";
import { activeKey, listDrafts, persist, type Draft } from "./drafts";

const props = defineProps<{ profile: Profile }>();
const list = ref<Summary[]>([]);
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
  drawer = ref(false);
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
let photos: SavedPhotos = {};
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
        photos: { ...photos },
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
function applySettings(value: Settings, images: SavedPhotos = {}) {
  photos = { ...photos, ...images };
  for (const k of Object.keys(slots) as Slot[])
    if (photos[k]?.id !== value[k]) delete photos[k];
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
    const restored = { ...d, fields: { ...d.fields }, photos: { ...d.photos } };
    let missing = false;
    for (const k of Object.keys(slots) as Slot[]) {
      const photo = restored.photos[k];
      if (!photo || photo.id !== restored.fields[k]) continue;
      try {
        await request<unknown>("media/" + photo.id);
      } catch (e) {
        if (e instanceof ApiError && e.status === 404) {
          try {
            const { id } = await uploadPhoto(
              photo.blob,
              k === "cutout_id",
              props.profile.csrf_token,
              new AbortController().signal,
              () => {},
            );
            restored.fields[k] = id;
            restored.photos[k] = { ...photo, id };
          } catch {
            missing = true;
          }
        }
      }
    }
    begin(current, restored.text, restored);
    if (missing)
      error.value = "草稿图片恢复失败，图片仍在本机。请联网后重新打开草稿。";
  } catch (e) {
    error.value = message(e);
  }
}
let taxonomyRequest = 0;
function created(kind: keyof Options, item: Taxon) {
  if (!options.value[kind].some((t) => t.id === item.id))
    options.value[kind].push(item);
  taxa();
}
async function taxa() {
  const ticket = ++taxonomyRequest;
  try {
    const [categories, tags] = await Promise.all([
      request<Taxon[]>("categories"),
      request<Taxon[]>("tags"),
    ]);
    if (ticket === taxonomyRequest) options.value = { categories, tags };
  } catch (e) {
    error.value = message(e);
  }
}
function refresh() {
  load();
  taxa();
}
let generation = 0;
const desk = ref<InstanceType<typeof EditorDesk>>();
const exit = ref(false),
  leaving = ref(false),
  failed = ref(false);
const linePref = preference("numbers", "1"),
  syncPref = preference("sync", "1");
const numbers = ref(linePref.get() === "1"),
  sync = ref(syncPref.get() === "1");
watch(numbers, (v) => linePref.set(v ? "1" : "0"));
watch(sync, (v) => syncPref.set(v ? "1" : "0"));
const duplicate = computed(
  () =>
    !!preview.value?.name &&
    list.value.some(
      (d) =>
        d.id !== dish.value?.id && key(d.name) === key(preview.value!.name!),
    ),
);
let timer: ReturnType<typeof setTimeout>;
let sequence = 0;
const message = (e: unknown) =>
  e instanceof Error ? e.message : "操作失败，请重试";
function schedule(value: string, immediate = false, composing = false) {
  text.value = value;
  stash();
  const seq = ++sequence;
  clearTimeout(timer);
  status.value = "正在更新…";
  if (composing) return;
  timer = setTimeout(
    async () => {
      try {
        const data = await request<Preview>(
          "recipe-previews",
          "POST",
          { markdown: value, include_lines: true },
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
async function load() {
  loading.value = true;
  error.value = "";
  const token = ++generation;
  try {
    const rows = new Map<string, Summary>();
    let cursor: string | null = null;
    do {
      const page: Page = await request<Page>(
        "dishes?limit=100" +
          (cursor ? "&cursor=" + encodeURIComponent(cursor) : ""),
      );
      if (token !== generation) return;
      page.items.forEach((d) => rows.set(d.id, d));
      cursor = page.next_cursor;
    } while (cursor);
    list.value = [...rows.values()];
  } catch (e) {
    if (token === generation) error.value = message(e);
  } finally {
    if (token === generation) loading.value = false;
  }
}
function begin(
  current?: Dish,
  initial = template,
  restore?: Draft,
  category?: string,
) {
  photos = { ...restore?.photos };
  dish.value = current;
  draftId = restore?.key || crypto.randomUUID();
  sessionStorage.setItem(activeKey, draftId);
  fields.value = restore?.fields ?? settings(current);
  if (!current && !restore && category) fields.value.category_id = category;
  baseline.value = settings(current);
  baseRev = restore?.rev ?? current?.rev;

  saved.value = current
    ? (current.recipe?.markdown ?? "# " + current.name)
    : "";
  preview.value = undefined;
  error.value = "";
  newer.value = undefined;
  version.value++;
  failed.value = false;
  exit.value = false;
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
  if (saving.value || leaving.value) return;
  if (dirty.value) exit.value = true;
  else leave();
}
async function finish(action: "save" | "keep" | "discard") {
  if (leaving.value || saving.value) return;
  leaving.value = true;
  try {
    if (action === "save") {
      await save();
      if (dirty.value || failed.value) {
        exit.value = false;
        return;
      }
    } else if (action === "keep") {
      await stash();
      if (local.value !== "本机已暂存") {
        error.value = "无法暂存，请复制正文后重试";
        exit.value = false;
        return;
      }
    } else await persist(draftId);
    leave();
  } catch (e) {
    error.value = message(e);
    exit.value = false;
  } finally {
    leaving.value = false;
  }
}
function leave() {
  exit.value = false;
  clearTimeout(timer);
  sequence++;
  sessionStorage.removeItem(activeKey);
  editing.value = false;

  newer.value = undefined;
  error.value = "";
  readDrafts();
  refresh();
}
async function save() {
  if (!dirty.value || saving.value || newer.value) return;
  failed.value = false;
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
    for (const k of Object.keys(slots) as Slot[])
      if (photos[k]?.id === baseline.value[k]) delete photos[k];
    if (same(fields.value, sent)) fields.value = settings(result);
    await stash();
  } catch (e) {
    error.value = message(e);
    failed.value = true;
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
  failed.value = false;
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
  sessionStorage.removeItem(activeKey);
  clearTimeout(timer);
  sequence++;
  window.removeEventListener("beforeunload", guard);
});
watchEffect(() => {
  const title = editing.value
    ? preview.value?.name || dish.value?.name || "新建菜谱"
    : "菜谱库";
  document.title = `${title} · Table for Two`;
});
watch(editing, () => {
  window.scrollTo(0, 0);
});
</script>
<template>
  <div class="studio">
    <Library
      v-show="!editing"
      :active="!editing"
      :list="list"
      :options="options"
      :profile="profile"
      :loading="loading"
      :drafts="drafts"
      :error="error"
      @refresh="refresh"
      @open="openDish"
      @create="begin(undefined, undefined, undefined, $event)"
      @example="begin(undefined, example)"
      @resume="resume"
      @discard="discard"
      @created="created"
      ><template #welcome><slot name="welcome" /></template
      ><template #default="menu"><slot v-bind="menu" /></template
    ></Library>
    <slot name="settings" />
    <div v-if="editing" class="workspace editing">
      <StudioBar
        :name="preview?.name || dish?.name || ''"
        :text="text"
        :existing="!!dish"
        :dirty="dirty"
        :saving="saving"
        :local="local"
        :failed="failed"
        :conflict="!!newer"
        :fields="fields"
        :options="options"
        :csrf="profile.csrf_token"
        :numbers="numbers"
        :sync="sync"
        @numbers="numbers = !numbers"
        @sync="sync = !sync"
        @back="back"
        @save="save"
        @jump="desk?.jump(preview?.lines?.title ?? 1)"
        @archive="panel = 'archive'"
        @settings="drawer = true"
        @created="created"
        @change="applySettings"
      />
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
      <EditorDesk
        ref="desk"
        :key="version"
        :text="text"
        :preview="preview"
        :status="status"
        :fields="fields"
        :options="options"
        :numbers="numbers"
        :sync="sync"
        :duplicate="duplicate"
        @change="schedule"
        @save="save"
        @sync="sync = !sync"
      />
      <Popup v-if="exit" title="退出编辑" :busy="leaving" @close="exit = false">
        <p>当前菜谱还有未保存到服务器的修改。</p>
        <div class="actions">
          <button :disabled="leaving" @click="finish('discard')">
            放弃修改</button
          ><button class="bordered" :disabled="leaving" @click="finish('keep')">
            保留草稿</button
          ><button
            class="accent"
            :disabled="leaving || !!newer"
            @click="finish('save')"
          >
            保存并退出
          </button>
        </div>
      </Popup>
    </div>
    <DishDrawer
      @created="created"
      v-if="drawer"
      :ingredients="
        preview?.content.ingredient_groups
          .filter((g) =>
            ['主料', '主材料', '食材', '食材清单', '用料', '材料'].includes(
              g.title,
            ),
          )
          .flatMap((g) => g.items.map((i) => i.name)) ?? []
      "
      :has-steps="!!preview?.content.steps.length"
      @rename="
        drawer = false;
        desk?.jump(preview?.lines?.title ?? 1);
      "
      :name="preview?.name || dish?.name || ''"
      :options="options"
      :csrf="profile.csrf_token"
      :initial="fields"
      @apply="applySettings"
      @cancel="drawer = false"
    />
    <ImportHistory
      v-if="panel && dish"
      :dish="dish"
      @close="panel = undefined"
    />
  </div>
</template>
