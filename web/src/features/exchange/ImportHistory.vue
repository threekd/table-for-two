<script setup lang="ts">
import { onMounted, ref } from "vue";
import { X, Download } from "@lucide/vue";
import { request } from "../account/api";
import type { Dish } from "../editor/types";
const p = defineProps<{ dish: Dish }>();
defineEmits<{ close: [] }>();
type RecordInfo = {
  id: string;
  filename: string;
  created_at: string;
  metadata: Record<string, unknown> & {
    _exchange?: { package?: unknown; action?: string };
  };
  history: { raw: string }[];
  text?: string;
};
const el = ref<HTMLDialogElement>(),
  records = ref<RecordInfo[]>([]),
  cursor = ref(""),
  busy = ref(false),
  error = ref("");
const path = "dishes/" + p.dish.id + "/imports";
const url = (r: RecordInfo) => "/api/v1/" + path + "/" + r.id + "/original";
async function load(r?: RecordInfo) {
  error.value = "";
  busy.value = true;
  try {
    if (r) {
      if (r.text) {
        r.text = undefined;
        return;
      }
      const response = await fetch(url(r), {
        redirect: "error",
        cache: "no-store",
      });
      if (!response.ok) throw Error("无法读取归档，请重试");
      r.text = await response.text();
    } else {
      const data = await request<{ items: RecordInfo[]; next_cursor: string }>(
        path + (cursor.value ? "?cursor=" + cursor.value : ""),
      );
      records.value.push(...data.items);
      cursor.value = data.next_cursor;
    }
  } catch (e) {
    error.value = (e as Error).message;
  } finally {
    busy.value = false;
  }
}
onMounted(() => {
  el.value!.showModal();
  load();
});
</script>
<template>
  <dialog
    class="drawer x-dialog x-history"
    aria-label="导入记录"
    ref="el"
    @cancel.prevent="$emit('close')"
  >
    <div class="x-head">
      <div>
        <h2>导入记录</h2>
        {{ dish.name }}
      </div>
      <button aria-label="关闭" @click="$emit('close')"><X /></button>
    </div>
    <div class="x-scroll">
      <div class="x-record" v-for="r in records" :key="r.id">
        <b>{{ new Date(r.created_at).toLocaleString() }}</b>
        <p>{{ r.filename }}</p>
        <small
          >{{
            r.metadata._exchange?.package
              ? "完整菜谱包 · Markdown 原件"
              : "Markdown"
          }}{{
            r.metadata._exchange?.action === "update"
              ? " · 更新已有菜谱"
              : r.metadata._exchange?.action === "create"
                ? " · 新建菜品"
                : ""
          }}</small
        >
        <button :disabled="busy" @click="load(r)">
          {{ r.text ? "收起原文" : "查看原文" }}</button><a
          :href="url(r)"
          download
          ><Download />下载原件</a
        >
        <pre v-if="r.text">{{ r.text }}</pre>
        <details v-if="r.history.length">
          <summary>历史制作记录</summary>
          <pre v-for="(h, i) in r.history" :key="i">{{ h.raw }}</pre>
        </details>
        <details v-if="Object.keys(r.metadata).length">
          <summary>导入元数据</summary>
          <pre>{{ r.metadata }}</pre>
        </details>
      </div>
      <p v-if="error" role="alert">{{ error }}</p>
      <button
        v-if="cursor || (!records.length && error)"
        :disabled="busy"
        @click="load()"
      >
        {{ error ? "重试" : "加载更多" }}
      </button>
      <p v-else-if="!records.length && !busy">还没有导入记录。</p>
      <small v-if="busy">读取中…</small>
    </div>
  </dialog>
</template>
