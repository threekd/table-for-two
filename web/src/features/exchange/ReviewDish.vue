<script setup lang="ts">
import { ref, computed, watch, onBeforeUnmount } from "vue";
import { Pencil } from "@lucide/vue";
import { diff, archived, type Row } from "./review";
import PhonePreview from "../editor/PhonePreview.vue";
const row = defineModel<Row>({ required: true });
defineProps<{ state: [number, string]; busy: boolean }>();
const emit = defineEmits<{ rename: [string, boolean]; retry: [] }>();
const info = computed(() => row.value.info);
const tab = ref("菜谱预览"),
  editing = ref(false),
  copy = ref(false),
  name = ref("");
watch(
  () => row.value.existing,
  (d) => {
    tab.value = d ? "内容对比" : "菜谱预览";
  },
  { immediate: true },
);
const before = computed(() => row.value.existing?.recipe?.markdown ?? "");
const after = computed(() => {
  const text = info.value?.markdown || row.value.raw;
  const target = row.value.existing;
  if (!target) return text;
  if (info.value?.kind === "dish_only") return before.value;
  return target.name === row.value.name
    ? text
    : text.replace(/^#\s+[^\r\n]+/m, () => "# " + target.name);
});
const changes = computed(() => diff(before.value, after.value));
const pictures = Object.values(row.value.images ?? {}).map((b) =>
  URL.createObjectURL(b),
);
onBeforeUnmount(() => pictures.forEach((url) => URL.revokeObjectURL(url)));
function edit(asCopy = false) {
  editing.value = true;
  copy.value = asCopy;
  name.value = row.value.name + (asCopy ? "（改良版）" : "");
  if (asCopy) row.value.selected = false;
}
function apply() {
  if (!name.value.trim()) return;
  editing.value = false;
  emit("rename", name.value.trim(), copy.value || row.value.copy);
}
</script>
<template>
  <div class="x-review">
    <div class="x-line">
      <h2>{{ row.name || row.file.name }}</h2>
      <span class="x-badge" :data-type="state[0]">{{
        row.existing
          ? row.existing.name === row.name
            ? "已存在同名菜品"
            : "来源匹配"
          : state[1]
      }}</span>
      <button
        v-if="
          !row.done &&
          !row.invalid &&
          !archived(row) &&
          info?.kind !== 'template'
        "
        title="修改菜名"
        @click="edit(!!row.existing)"
      >
        <Pencil />
      </button>
    </div>
    <p v-if="row.error" role="alert">
      {{ row.error }}
      <button v-if="!row.invalid" class="bordered" @click="emit('retry')">
        重新核对
      </button>
    </p>
    <p v-if="row.done">{{ row.done }}</p>
    <template v-else-if="info">
      <p v-if="archived(row)">
        此文件已导入过，关联菜品为「{{ info.matches[0].dish.name }}」。
      </p>
      <p v-else-if="info.matches.length > 1">
        匹配到多道菜品，请确认来源和菜名后再导入。
      </p>
      <p v-if="state[1] === '批内重复'">
        本批存在重复菜谱，请只勾选一份或修改菜名。
      </p>
      <p v-if="row.existing && row.existing.name !== row.name" class="x-warn">
        匹配到「{{ row.existing.name }}」，更新时保留原菜名。
      </p>
      <div v-if="row.existing" class="x-options">
        <label
          ><input
            type="radio"
            name="resolve"
            :checked="!row.selected && !editing"
            @change="
              editing = false;
              row.selected = false;
            "
          />跳过导入</label
        >
        <label
          ><input
            type="radio"
            name="resolve"
            :disabled="row.copy"
            :checked="row.selected"
            @change="
              editing = false;
              row.selected = true;
            "
          />更新已有菜谱</label
        >
        <label
          ><input
            type="radio"
            name="resolve"
            :checked="editing && copy"
            @change="edit(true)"
          />另存为新菜品</label
        >
      </div>
      <p v-if="row.copy && row.existing">新菜名已存在，请重新命名。</p>
      <form v-if="editing" class="x-line" @submit.prevent="apply">
        <input
          aria-label="新菜名"
          type="text"
          maxlength="100"
          v-model="name"
          required
        />
        <button type="button" @click="editing = false">取消</button
        ><button class="bordered" :disabled="busy || !name.trim()">
          重新识别
        </button>
      </form>
      <template v-if="row.pack">
        <div class="x-package">
          <img v-for="src in pictures" :key="src" :src="src" alt="菜品图片" />
          <div>
            {{ row.pack.category || "未分类" }} ·
            {{ row.pack.tags.map((t) => t.name).join("、") || "无标签"
            }}<small>{{ row.pack.summary }}</small>
          </div>
        </div>
        <label v-if="row.pack.is_listed && !row.existing"
          ><input type="checkbox" v-model="row.restore" />恢复原上架状态</label
        >
        <label v-if="pictures.length && !row.existing"
          ><input type="checkbox" v-model="row.without" />不导入图片</label
        >
      </template>
      <p v-for="warning in row.warnings" :key="warning" class="x-warn">
        {{ warning }}
      </p>
      <details
        v-if="row.selected && row.existing && (row.pack || info.metadata.tags)"
      >
        <summary>更新范围 · 默认仅更新正文</summary>
        <div class="x-options">
          <label
            ><input
              type="checkbox"
              value="tags"
              v-model="row.fields"
            />追加标签</label
          >
          <template v-if="row.pack">
            <label
              ><input
                type="checkbox"
                value="category"
                v-model="row.fields"
              />替换分类</label
            >
            <label
              ><input
                type="checkbox"
                value="summary"
                v-model="row.fields"
              />替换简介</label
            >
            <label v-if="row.images?.cover"
              ><input
                type="checkbox"
                value="cover"
                v-model="row.fields"
              />替换封面</label
            >
            <label v-if="row.images?.cutout"
              ><input
                type="checkbox"
                value="cutout"
                v-model="row.fields"
              />替换透明图</label
            >
          </template>
        </div>
      </details>
      <p v-if="info.kind === 'dish_only'" class="x-warn">
        {{
          row.existing
            ? "缺少步骤，不会替换已有正文。"
            : "未识别到步骤，导入后可继续补充。"
        }}
      </p>
      <div class="x-tabs">
        <button
          v-for="item in [
            ...(row.existing ? ['内容对比'] : []),
            '菜谱预览',
            'Markdown 原文',
          ]"
          :key="item"
          :aria-pressed="tab === item"
          @click="tab = item"
        >
          {{ item }}
        </button>
      </div>
      <p v-for="(issue, i) in info.issues" :key="i" class="x-warn">
        {{ issue.line ? "第 " + issue.line + " 行 · " : "" }}{{ issue.message }}
      </p>
      <div v-if="tab === '内容对比'" class="x-diff">
        <b>当前菜谱</b><b>即将导入</b>
        <template v-if="changes"
          ><template v-for="(line, i) in changes" :key="i">
            <span :class="{ minus: line.changed && line.left }">{{
              line.left
            }}</span><span :class="{ plus: line.changed && line.right }">{{
              line.right
            }}</span>
          </template></template
        >
        <template v-else>
          <pre>{{ before }}</pre>
          <pre>{{ after }}</pre>
        </template>
      </div>
      <pre v-else-if="tab === 'Markdown 原文'">{{ row.raw }}</pre>
      <PhonePreview
        v-else-if="info.preview"
        :preview="{ ...info.preview, issues: [] }"
        status=""
      />
      <details v-if="info.history.length">
        <summary>历史制作记录</summary>
        <pre v-for="(h, i) in info.history" :key="i">{{ h.raw }}</pre>
      </details>
    </template>
  </div>
</template>
