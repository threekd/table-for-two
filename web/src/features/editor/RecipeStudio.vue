<script setup lang="ts">
import { computed, onBeforeUnmount, onMounted, ref, watch } from "vue";
import {
  ArrowLeft,
  BookOpen,
  CheckCircle2,
  ChevronRight,
  Plus,
  Save,
  Utensils,
} from "@lucide/vue";
import Bowls from "../../BrandBowls.vue";
import { request, ApiError, type Profile } from "../account/api";
import type { Page, Dish, Summary, Preview } from "./types";
import PhonePreview from "./PhonePreview.vue";
import { defineAsyncComponent } from "vue";
const MarkdownEditor = defineAsyncComponent(
  () => import("./MarkdownEditor.vue"),
);
import example from "../../../../docs/design/recipe-example.md?raw";
import "./studio.css";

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
const dirty = computed(() => text.value !== saved.value);
const template =
  "# 菜名\n\n## 食材\n\n### 主料\n\n- \n\n## 备菜\n\n- \n\n## 做法\n\n1. ";
let timer: ReturnType<typeof setTimeout>;
let sequence = 0;
const message = (e: unknown) =>
  e instanceof Error ? e.message : "操作失败，请重试";
function schedule(value: string, immediate = false) {
  text.value = value;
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
  try {
    const page = await request<Page>(
      "dishes" +
        (more && cursor.value
          ? "?cursor=" + encodeURIComponent(cursor.value)
          : ""),
    );
    list.value = more ? [...list.value, ...page.items] : page.items;
    cursor.value = page.next_cursor;
  } catch (e) {
    error.value = message(e);
  } finally {
    loading.value = false;
  }
}
function begin(current?: Dish, initial = template) {
  dish.value = current;
  saved.value = current
    ? (current.recipe?.markdown ?? "# " + current.name)
    : "";
  preview.value = undefined;
  error.value = "";
  newer.value = undefined;
  version.value++;
  editing.value = true;
  schedule(current ? saved.value : initial, true);
}
async function openDish(id: string) {
  loading.value = true;
  try {
    begin(await request<Dish>("dishes/" + id));
  } catch (e) {
    error.value = message(e);
  } finally {
    loading.value = false;
  }
}
function back() {
  if (
    saving.value ||
    (dirty.value && !confirm("还有未保存的修改，确定离开编辑器吗？"))
  )
    return;
  clearTimeout(timer);
  sequence++;
  editing.value = false;
  load();
}
async function save() {
  if (!dirty.value || saving.value || newer.value) return;
  saving.value = true;
  error.value = "";
  const markdown = text.value;
  const d = dish.value;
  try {
    const result = await request<Dish>(
      d ? "dishes/" + d.id : "dishes",
      d ? "PUT" : "POST",
      d
        ? {
            markdown,
            rev: d.rev,
            summary: d.summary,
            flavor: d.flavor,
            is_listed: d.is_listed,
            tag_ids: [],
            category_id: null,
            cover_id: null,
            cutout_id: null,
          }
        : { markdown },
      props.profile.csrf_token,
    );
    dish.value = result;
    saved.value = markdown;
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
    if (confirm("放弃本页修改，载入服务器版本？")) begin(newer.value);
    return;
  }
  dish.value = newer.value;
  saved.value = newer.value.recipe?.markdown ?? "# " + newer.value.name;
  error.value = "";
  newer.value = undefined;
}
function guard(e: BeforeUnloadEvent) {
  if (editing.value && dirty.value) e.preventDefault();
}
onMounted(() => {
  load();
  window.addEventListener("beforeunload", guard);
});
onBeforeUnmount(() => {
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
      <button class="nav" @click="back" :disabled="saving">
        <BookOpen />菜谱库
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
          菜谱库<span v-if="editing">
            / {{ preview?.name || dish?.name || "新菜谱" }}</span
          >
        </h1>
        <template v-if="editing">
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
        <button v-else class="accent" @click="begin()" :disabled="loading">
          <Plus />新建菜谱
        </button>
      </header>
      <div v-if="error" role="alert" class="error">{{ error }}</div>
      <div v-if="newer" class="compare">
        <details open>
          <summary>查看服务器版本 · 第 {{ newer.rev }} 版</summary>
          <pre>{{ newer.recipe?.markdown || newer.name }}</pre>
        </details>
        <button @click="review(false)">载入服务器版本</button
        ><button @click="review(true)">已核对，继续编辑本地版本</button>
      </div>
      <div v-if="editing" class="split">
        <MarkdownEditor
          :key="version"
          :initial="text"
          @change="schedule"
          @save="save"
        />
        <PhonePreview :preview="preview" :status="status" />
      </div>
      <div v-else class="library">
        <div class="intro">
          <Utensils />
          <div>
            <h2>洋葱炒鸡蛋</h2>
            <p>用示例试试 Markdown 录入，保存后即可在手机查阅。</p>
          </div>
          <button @click="begin(undefined, example)" :disabled="loading">
            使用示例
          </button>
        </div>
        <h3>全部菜谱</h3>
        <div v-if="!list.length" class="blank">
          {{ loading ? "正在加载…" : "还没有菜谱，试着记录第一道菜吧。" }}
        </div>
        <button
          class="row"
          v-for="item in list"
          :key="item.id"
          @click="openDish(item.id)"
          :disabled="loading"
        >
          <strong>{{ item.name }}</strong><span>{{
            item.main_ingredients.join(" · ") || "—"
          }}</span>
          <small>{{
            item.has_steps ? "已录入" : "待补充菜谱"
          }}</small><ChevronRight />
        </button>
        <button v-if="cursor" :disabled="loading" @click="load(true)">
          加载更多
        </button>
      </div>
    </div>
  </div>
</template>
