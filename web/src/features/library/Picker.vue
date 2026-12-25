<script setup lang="ts">
defineOptions({ name: "LibraryPicker" });
import { computed, ref, nextTick } from "vue";
import { Check, Plus, X } from "@lucide/vue";
import { request } from "../account/api";
import type { Taxon } from "../editor/types";
import { key, tint, frequent } from "./catalog";
const props = defineProps<{
  items: Taxon[];
  csrf: string;
  category?: boolean;
  filter?: boolean;
  inline?: boolean;
}>();
const ids = defineModel<string[]>({ required: true });
const emit = defineEmits<{ created: [Taxon]; choose: []; busy: [boolean] }>();
const field = ref<HTMLInputElement>();
const q = ref(""),
  busy = ref(false),
  error = ref(""),
  expand = ref(false);
const results = computed(() => {
  const all = props.items.filter((t) => key(t.name).includes(key(q.value)));
  return props.category ? all : all.sort(frequent);
});
const shown = computed(() =>
  props.inline && !q.value && !expand.value
    ? results.value.slice(0, 10)
    : results.value,
);
const exact = computed(() =>
  results.value.find((t) => key(t.name) === key(q.value)),
);
function toggle(id: string) {
  ids.value = props.category
    ? id
      ? [id]
      : []
    : ids.value.includes(id)
      ? ids.value.filter((i) => i !== id)
      : [...ids.value, id];
  if (props.category) emit("choose");
}
async function create() {
  if (busy.value || !key(q.value)) return;
  if (exact.value) {
    toggle(exact.value.id);
    q.value = "";
    return;
  }
  busy.value = true;
  emit("busy", true);
  error.value = "";
  try {
    const item = await request<Taxon>(
      props.category ? "categories" : "tags",
      "POST",
      { name: q.value.trim() },
      props.csrf,
    );
    emit("created", { ...item, dish_count: 0 });
    q.value = "";
    if (!props.filter) toggle(item.id);
  } catch (e) {
    error.value = (e as Error).message;
  } finally {
    busy.value = false;
    emit("busy", false);
    nextTick(() => field.value?.focus());
  }
}
</script>
<template>
  <div class="picker" :inert="busy">
    <div class="chosen" v-if="!category && ids.length">
      <button
        v-for="t in items.filter((i) => ids.includes(i.id))"
        :key="t.id"
        class="pill"
        :style="tint(t)"
        @click="toggle(t.id)"
      >
        {{ t.name }}<X />
      </button>
    </div>
    <input
      ref="field"
      v-model="q"
      :autofocus="!inline"
      maxlength="100"
      :placeholder="category ? '搜索或新增分类' : '搜索或新增标签'"
      :disabled="busy"
      @keydown.enter.prevent="!$event.isComposing && create()"
      @input="error = ''"
    />
    <button v-if="key(q) && !exact" :disabled="busy" @click="create">
      <Plus />创建{{ filter ? "" : "并选中" }}「{{ q.trim() }}」
    </button>
    <p role="alert" v-if="error">{{ error }}</p>
    <div class="choices" :class="{ compact: inline }">
      <button v-if="category && !q" @click="toggle('')">
        未分类 <Check v-if="!ids.length" />
      </button>
      <button
        v-for="t in shown"
        :key="t.id"
        :aria-pressed="ids.includes(t.id)"
        @click="toggle(t.id)"
      >
        <span :class="{ pill: !category }" :style="category ? {} : tint(t)">{{
          t.name
        }}</span><small v-if="!inline">{{ t.dish_count ?? 0 }}</small
        ><Check v-if="ids.includes(t.id)" />
      </button>
      <button
        v-if="inline && !q && results.length > 10"
        @click="expand = !expand"
      >
        {{ expand ? "收起" : "展开全部" }}
      </button>
    </div>
  </div>
</template>
