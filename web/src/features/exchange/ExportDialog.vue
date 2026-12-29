<script setup lang="ts">
import { ref, computed, onMounted } from "vue";
import { Layers, FileText, Archive, Download, X } from "@lucide/vue";
import type { Summary } from "../editor/types";
import { downloadDishes } from "./download";
const p = defineProps<{
  all: Summary[];
  filtered?: Summary[];
  fixed?: Summary[];
  csrf: string;
}>();
const emit = defineEmits<{ close: [] }>();
const el = ref<HTMLDialogElement>(),
  busy = ref(false),
  error = ref(""),
  include = ref(true),
  scope = ref("all");
const formats = [
  {
    id: "markdown",
    name: "Markdown 菜谱",
    text: "仅包含菜谱正文，适合阅读和编辑。",
    icon: FileText,
  },
  {
    id: "package",
    name: "完整菜谱包",
    text: "包含菜谱、菜品信息及图片，可重新导入。",
    icon: Archive,
  },
];
const format = ref<"markdown" | "package">(
  localStorage.getItem("tft.export") === "package" ? "package" : "markdown",
);
const rows = computed(() =>
  (
    p.fixed ?? (scope.value === "filter" && p.filtered ? p.filtered : p.all)
  ).filter((d) => !d.is_simple),
);
const pending = computed(() => rows.value.filter((r) => !r.has_steps).length);
const chosen = computed(() =>
  rows.value.filter((r) => include.value || r.has_steps),
);
const filename = computed(() => {
  if (chosen.value.length === 1 && format.value === "markdown")
    return chosen.value[0].name.replace(/[\\/:*?"<>|]/g, "_") + ".md";
  const d = new Date();
  return (
    "table-for-two_" +
    [d.getFullYear(), d.getMonth() + 1, d.getDate()]
      .map((n) => String(n).padStart(2, "0"))
      .join("") +
    ".zip"
  );
});
async function download() {
  busy.value = true;
  error.value = "";
  try {
    await downloadDishes(
      chosen.value.map((r) => r.id),
      p.csrf,
      format.value,
      filename.value.endsWith(".zip") ? filename.value : undefined,
    );
    localStorage.setItem("tft.export", format.value);
    emit("close");
  } catch (e) {
    error.value = (e as Error).message;
  } finally {
    busy.value = false;
  }
}
onMounted(() => el.value!.showModal());
</script>
<template>
  <dialog
    ref="el"
    class="x-dialog x-export"
    aria-label="导出菜谱"
    @cancel.prevent="!busy && emit('close')"
  >
    <div class="x-head">
      <h2>导出菜谱</h2>
      <button aria-label="关闭" :disabled="busy" @click="emit('close')">
        <X />
      </button>
    </div>
    <div class="x-scroll" :inert="busy">
      <h3><Layers />导出范围</h3>
      <p v-if="fixed">
        {{
          fixed.length === 1
            ? fixed[0].name
            : "已选择 " + fixed.length + " 道菜"
        }}
      </p>
      <template v-else>
        <label
          ><input type="radio" v-model="scope" value="all" />全部菜谱<small
            >{{ all.length }} 道</small
          ></label
        >
        <label v-if="filtered"
          ><input
            type="radio"
            v-model="scope"
            value="filter"
          />当前筛选结果<small>{{ filtered.length }} 道</small></label
        >
      </template>
      <h3><FileText />导出格式</h3>
      <label class="x-format" v-for="f in formats" :key="f.id"
        ><component :is="f.icon" /><span
          ><b>{{ f.name }}</b
          ><small>{{ f.text }}</small></span
        ><input type="radio" v-model="format" :value="f.id"
      /></label>
      <label v-if="pending"
        ><input type="checkbox" v-model="include" />包含待补充菜谱<small
          >{{ pending }} 道</small
        ></label
      >
      <p role="alert" v-if="chosen.length > 100">
        每次最多导出 100 道菜，请分批选择
      </p>
      <p role="alert" v-if="error">{{ error }}</p>
    </div>
    <div class="x-foot">
      <div>
        将导出 {{ chosen.length }} 份菜谱<small v-if="chosen.length">{{
          filename
        }}</small>
      </div>
      <button class="bordered" :disabled="busy" @click="emit('close')">
        取消</button
      ><button
        class="accent"
        :disabled="busy || !chosen.length || chosen.length > 100"
        @click="download"
      >
        <Download />{{ busy ? "打包中…" : "导出" }}
      </button>
    </div>
  </dialog>
</template>
