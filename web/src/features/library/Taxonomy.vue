<script setup lang="ts">
defineOptions({ name: "TaxonomyManager" });
import { computed, ref } from "vue";
import {
  GripVertical,
  Plus,
  Pencil,
  Trash2,
  ArrowUp,
  ArrowDown,
  Merge,
} from "@lucide/vue";
import type { Options, Taxon } from "../editor/types";
import { request } from "../account/api";
const props = defineProps<{ options: Options; csrf: string }>();
const emit = defineEmits<{ refresh: [] }>();
const search = ref(""),
  busy = ref(false),
  notice = ref(""),
  drag = ref(-1),
  dialog = ref<HTMLDialogElement>();
const kinds = ["categories", "tags"] as const;
type Kind = (typeof kinds)[number];
const kind = ref<Kind>("categories"),
  mode = ref<"name" | "remove" | "merge">("name"),
  item = ref<Taxon>(),
  name = ref(""),
  target = ref(""),
  error = ref("");
const title = (k: Kind) => (k === "categories" ? "分类" : "标签");
const verb = computed(() =>
  mode.value === "name"
    ? item.value
      ? "重命名"
      : "新建"
    : mode.value === "remove"
      ? "移除"
      : "合并",
);
function show(k: Kind, row?: Taxon, action: typeof mode.value = "name") {
  kind.value = k;
  mode.value = action;
  item.value = row;
  name.value = row?.name ?? "";
  target.value = "";
  error.value = "";
  dialog.value?.showModal();
}
async function submit() {
  if (busy.value) return;
  const t = item.value,
    other = props.options.tags.find((r) => r.id === target.value);
  const body =
    mode.value === "name"
      ? { name: name.value, rev: t?.rev }
      : { rev: t?.rev, target_id: other?.id, target_rev: other?.rev };
  const path =
    kind.value +
    (t ? "/" + t.id : "") +
    (mode.value === "name" ? "" : "/" + mode.value);
  busy.value = true;
  error.value = "";
  try {
    const res = await request<{ affected_count?: number }>(
      path,
      t && mode.value === "name" ? "PATCH" : "POST",
      body,
      props.csrf,
    );
    notice.value =
      res.affected_count === undefined
        ? "已" + verb.value + title(kind.value)
        : "已" + verb.value + "，涉及 " + res.affected_count + " 道菜";
    search.value = "";
    dialog.value?.close();
    emit("refresh");
  } catch (e) {
    error.value = (e as Error).message;
  } finally {
    busy.value = false;
  }
}
async function move(from: number, to: number) {
  const sorted = [...props.options.categories];
  if (busy.value || from < 0 || from === to || to < 0 || to >= sorted.length)
    return;
  sorted.splice(to, 0, ...sorted.splice(from, 1));
  busy.value = true;
  try {
    await request(
      "categories/order",
      "PUT",
      { items: sorted.map(({ id, rev }) => ({ id, rev })) },
      props.csrf,
    );
    notice.value = "已更新分类顺序";
    emit("refresh");
  } catch (e) {
    notice.value = (e as Error).message;
    emit("refresh");
  } finally {
    busy.value = false;
  }
}
</script>
<template>
  <div class="taxonomy">
    <div v-if="notice" role="status">{{ notice }}</div>
    <div class="taxbox" v-for="k in kinds" :key="k">
      <div class="line">
        <h2>{{ k === "categories" ? "菜品分类" : "标签管理" }}</h2>
        <button
          :class="k === 'tags' ? 'accent' : 'bordered'"
          @click="show(k)"
          :disabled="busy"
        >
          <Plus />新建{{ title(k) }}
        </button>
      </div>
      <p v-if="k === 'categories'">拖动分类或用箭头调整菜单顺序</p>
      <input
        v-else
        type="search"
        v-model="search"
        placeholder="搜索标签"
        aria-label="搜索标签"
      />
      <div class="line taxhead">
        <strong>{{ title(k) }}</strong><span>关联菜品</span><span>操作</span>
      </div>
      <div
        v-for="(t, i) in options[k].filter(
          (v) =>
            k === 'categories' ||
            v.name.toLowerCase().includes(search.trim().toLowerCase()),
        )"
        :key="t.id"
        class="line taxrow"
        :draggable="k === 'categories'"
        @dragstart="drag = i"
        @dragend="drag = -1"
        @dragover.prevent
        @drop.prevent="k === 'categories' && move(drag, i)"
      >
        <GripVertical v-if="k === 'categories'" /><strong
          ><span
            :class="{ pill: k === 'tags' }"
            :data-tone="Number(t.id) % 4"
            >{{ t.name }}</span
          ></strong
        >
        <small>{{ t.dish_count }} 道</small>
        <template v-if="k === 'categories'">
          <button
            :title="'上移 ' + t.name"
            :disabled="busy || !i"
            @click="move(i, i - 1)"
          >
            <ArrowUp />
          </button>
          <button
            :title="'下移 ' + t.name"
            :disabled="busy || i === options.categories.length - 1"
            @click="move(i, i + 1)"
          >
            <ArrowDown />
          </button>
        </template>
        <button
          v-else
          :title="'合并 ' + t.name"
          :disabled="busy || options.tags.length < 2"
          @click="show(k, t, 'merge')"
        >
          <Merge />合并
        </button>
        <button
          :title="'重命名 ' + t.name"
          :disabled="busy"
          @click="show(k, t)"
        >
          <Pencil />
        </button>
        <button
          :title="'移除 ' + t.name"
          :disabled="busy"
          @click="show(k, t, 'remove')"
        >
          <Trash2 />
        </button>
      </div>
      <p v-if="!options[k].length">还没有{{ title(k) }}，点击上方按钮新建。</p>
    </div>
    <dialog
      ref="dialog"
      class="prompt"
      @cancel="busy && $event.preventDefault()"
    >
      <form @submit.prevent="submit">
        <h2>{{ verb }}{{ title(kind) }}</h2>
        <input
          v-if="mode === 'name'"
          v-model="name"
          :aria-label="title(kind) + '名称'"
          :placeholder="title(kind) + '名称'"
          required
          maxlength="100"
          autofocus
        />
        <template v-else-if="mode === 'merge'"
          ><p>
            将「{{ item?.name }}」关联的
            {{ item?.dish_count }}
            道菜并入以下标签。重复关联会自动合并，原标签将移除。
          </p>
          <select aria-label="保留的标签" required v-model="target">
            <option value="">选择保留的标签</option>
            <option
              v-for="t in options.tags.filter((t) => t.id !== item?.id)"
              :key="t.id"
              :value="t.id"
            >
              {{ t.name }}
            </option>
          </select></template
        >
        <p v-else>
          确定移除「{{ item?.name }}」？关联的 {{ item?.dish_count }} 道菜{{
            kind === "categories" ? "将移至未分类" : "会保留其他标签"
          }}。
        </p>
        <p role="alert" v-if="error">{{ error }}</p>
        <div class="line">
          <button type="button" @click="dialog?.close()" :disabled="busy">
            取消</button
          ><button class="accent" :disabled="busy">确认{{ verb }}</button>
        </div>
      </form>
    </dialog>
  </div>
</template>
