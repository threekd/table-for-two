<script setup lang="ts">
defineOptions({ name: "LibraryTaxonomy" });
import { computed, nextTick, ref, watch } from "vue";
import {
  ArrowUp,
  ArrowDown,
  Ellipsis,
  GripVertical,
  Check,
  X,
  Plus,
  Pencil,
  Trash2,
} from "@lucide/vue";
import { request } from "../account/api";
import type { Taxon } from "../editor/types";
import { useOrder } from "./menuOrder";
import Popup from "./Popup.vue";
import {
  frequent,
  key,
  nameOrder,
  tint,
  tone,
  colors,
  colorNames,
} from "./catalog";
const props = defineProps<{
  items: Taxon[];
  csrf: string;
  tags?: boolean;
  sidebar?: boolean;
  unassigned?: number;
  active?: string;
}>();
const emit = defineEmits<{
  dirty: [boolean];
  refresh: [];
  select: [string];
  busy: [boolean];
}>();
const {
  groups,
  move: reorder,
  dirty,
  reset,
  step,
  undoStack,
  redoStack,
} = useOrder();
const baseline = ref<Taxon[]>([]);
watch(
  () => props.items,
  (v) => {
    if (!dirty.value) {
      baseline.value = v;
      reset([
        { category_id: null, order_version: "", ids: v.map((t) => t.id) },
      ]);
    }
  },
  { immediate: true },
);
watch(dirty, (v) => emit("dirty", v));
async function commit() {
  await run(async () => {
    const saved = await request<Taxon[]>(
      path.value + "/order",
      "PUT",
      { items: ordered.value.map(({ id, rev }) => ({ id, rev })) },
      props.csrf,
    );
    const counts = new Map(baseline.value.map((t) => [t.id, t.dish_count]));
    baseline.value = saved.map((t) => ({ ...t, dish_count: counts.get(t.id) }));
    reset(groups.value);
  });
}
const query = ref(""),
  name = ref(""),
  editing = ref<Taxon>(),
  removing = ref<Taxon>(),
  destination = ref(""),
  shade = ref(0),
  busy = ref(false),
  error = ref(""),
  sort = ref("manual"),
  unused = ref(false);
const menu = ref<Taxon>(),
  anchor = ref<HTMLElement>(),
  drag = ref(""),
  mark = ref(-1),
  input = ref<HTMLInputElement>();
const label = computed(() => (props.tags ? "标签" : "分类"));
const path = computed(() => (props.tags ? "tags" : "categories"));
const manual = computed(
  () =>
    !props.tags ||
    (sort.value === "manual" && !unused.value && !key(query.value)),
);
const canMove = computed(
  () =>
    !props.sidebar &&
    manual.value &&
    !busy.value &&
    !editing.value &&
    !removing.value,
);
const ordered = computed(() => {
  if (!dirty.value) return baseline.value;
  const byId = new Map(baseline.value.map((t) => [t.id, t]));
  return groups.value[0].ids.map((id) => byId.get(id)!);
});
const rows = computed(() => {
  if (manual.value) return ordered.value;
  const filtered = ordered.value.filter(
    (t) =>
      (!unused.value || !t.dish_count) &&
      key(t.name).includes(key(query.value)),
  );
  if (sort.value === "name")
    return filtered.sort((a, b) => nameOrder.compare(a.name, b.name));
  if (sort.value === "frequent") return filtered.sort(frequent);
  return filtered;
});
async function run(fn: () => Promise<void>) {
  if (busy.value) return;
  busy.value = true;
  emit("busy", true);
  error.value = "";
  try {
    await fn();
    emit("refresh");
  } catch (e) {
    error.value = (e as Error).message;
    if (editing.value) nextTick(() => input.value?.focus());
  } finally {
    busy.value = false;
    emit("busy", false);
  }
}
function cancel() {
  editing.value = undefined;
  error.value = "";
}
function edit(item?: Taxon) {
  menu.value = undefined;
  error.value = "";
  name.value = item?.name ?? "";
  editing.value = item ?? { id: "", name: "", rev: 0 };
  shade.value = item ? tone(item) : props.items.length % 8;
  nextTick(() => {
    input.value?.focus();
    input.value?.select();
  });
}
function save(stay = false) {
  const t = editing.value;
  if (!t || busy.value) return;
  if (!key(name.value)) {
    error.value = "名称不能为空";
    return;
  }
  if (
    props.items.some((i) => i.id !== t.id && key(i.name) === key(name.value))
  ) {
    error.value = "已有同名" + label.value;
    return;
  }
  run(async () => {
    await request(
      path.value + (t.id ? "/" + t.id : ""),
      t.id ? "PATCH" : "POST",
      {
        name: name.value.trim(),
        rev: t.rev || undefined,
        tone: props.tags ? shade.value : undefined,
      },
      props.csrf,
    );
    cancel();
    if (stay && !t.id) nextTick(() => edit());
  });
}
function move(id: string, to: number) {
  if (!canMove.value) return;
  const items = rows.value.map(({ id, rev }) => ({ id, rev })),
    from = items.findIndex((t) => t.id === id);
  menu.value = undefined;
  mark.value = -1;
  if (from < 0 || from === to || to < 0 || to >= items.length) return;
  reorder(0, id, to);
}
function drop() {
  const from = rows.value.findIndex((t) => t.id === drag.value);
  if (mark.value >= 0)
    move(drag.value, mark.value - (from < mark.value ? 1 : 0));
  drag.value = "";
}
function ask(t: Taxon) {
  menu.value = undefined;
  destination.value = "";
  removing.value = t;
  error.value = "";
}
function remove() {
  const t = removing.value!,
    target = props.items.find((i) => i.id === destination.value);
  run(async () => {
    await request(
      path.value + "/" + t.id + "/remove",
      "POST",
      { rev: t.rev, target_id: target?.id, target_rev: target?.rev },
      props.csrf,
    );
    removing.value = undefined;
  });
}
</script>
<template>
  <div class="tax-list" :class="{ side: sidebar }">
    <div v-if="!sidebar" class="line tax-title">
      <template v-if="tags"
        ><input
          v-model="query"
          :disabled="!!editing || dirty || busy"
          type="search"
          placeholder="搜索标签"
        /><select v-model="unused" :disabled="!!editing || dirty || busy">
          <option :value="false">全部标签</option>
          <option :value="true">未使用</option></select
        ><select
          v-model="sort"
          aria-label="标签排序方式"
          :disabled="!!editing || dirty || busy"
        >
          <option value="manual">自定义排序</option>
          <option value="frequent">使用最多</option>
          <option value="name">按名称</option>
        </select></template
      >
      <button
        :disabled="busy || !!editing"
        v-if="!dirty"
        :aria-label="'新增' + label"
        @click="edit()"
      >
        <Plus />新增{{ label }}
      </button>
    </div>
    <small v-if="tags && !manual"
      >切换到全部标签、清空搜索并选择自定义排序后，可拖动左侧手柄。</small
    >
    <div
      v-if="!sidebar && manual && !editing && (dirty || redoStack.length)"
      class="line"
    >
      <button :disabled="!undoStack.length || busy" @click="step()">撤销</button
      ><button :disabled="!redoStack.length || busy" @click="step(true)">
        重做</button
      ><button class="accent" :disabled="!dirty || busy" @click="commit">
        保存排序
      </button>
    </div>
    <div class="tax-scroll">
      <template
        v-for="(t, i) in [
          ...rows,
          ...(editing && !editing.id ? [editing] : []),
        ]"
        :key="t.id"
      >
        <div
          v-if="editing?.id === t.id"
          class="tax-form"
          @keydown.esc.stop.prevent="!busy && cancel()"
        >
          <div class="line">
            <input
              :ref="(el) => (input = el as HTMLInputElement)"
              v-model="name"
              maxlength="100"
              :aria-label="label + '名称'"
              :disabled="busy"
              @blur="!tags && !name && !busy && !t.id && cancel()"
              @keydown.enter.prevent="
                !$event.isComposing && save($event.shiftKey)
              "
            />
            <button
              :disabled="busy"
              title="保存名称"
              @mousedown.prevent
              @click="save()"
            >
              <Check /></button
            ><button :disabled="busy" title="取消" @click="cancel">
              <X />
            </button>
          </div>
          <div v-if="tags" class="swatches">
            <button
              v-for="(c, n) in colors"
              :key="c"
              :title="colorNames[n]"
              :aria-pressed="shade === n"
              :style="{ background: c }"
              @click="shade = n"
            >
              <Check v-if="shade === n" />
            </button>
          </div>
          <small role="alert" v-if="error">{{ error }}</small>
        </div>
        <div
          v-else
          class="tax-line"
          :class="{
            current: t.id === active,
            before: mark === i,
            after: mark === rows.length && i === rows.length - 1,
          }"
          @dragover.prevent="
            canMove &&
            drag &&
            (mark =
              i +
              Number(
                $event.clientY >
                  ($event.currentTarget as HTMLElement).getBoundingClientRect()
                    .top +
                    ($event.currentTarget as HTMLElement).offsetHeight / 2,
              ))
          "
          @drop.prevent="drop"
        >
          <span
            v-if="!sidebar && manual"
            class="grip"
            :draggable="canMove"
            :title="'拖动排序 ' + t.name"
            :aria-label="'调整顺序 ' + t.name"
            :tabindex="canMove ? 0 : -1"
            @keydown.up.prevent="move(t.id, i - 1)"
            @keydown.down.prevent="move(t.id, i + 1)"
            @dragstart="
              drag = t.id;
              $event.dataTransfer?.setData('text/plain', t.id);
            "
            @dragend="
              drag = '';
              mark = -1;
            "
            ><GripVertical
          /></span>
          <button
            v-if="sidebar"
            class="tax-name"
            :title="t.name"
            @click="emit('select', t.id)"
          >
            <span>{{ t.name }}</span><small>{{ t.dish_count }}</small>
          </button>
          <template v-else
            ><span
              class="tax-label"
              :class="{ pill: tags }"
              :style="tags ? tint(t) : {}"
              >{{ t.name }}</span
            ><small>{{ t.dish_count }} 道菜</small></template
          >
          <template v-if="tags"
            ><button
              :disabled="busy || !!editing || dirty"
              :title="'编辑 ' + t.name"
              @click="edit(t)"
            >
              <Pencil /></button
            ><button
              :disabled="busy || !!editing || dirty"
              :title="'删除 ' + t.name"
              @click="ask(t)"
            >
              <Trash2 /></button
          ></template>
          <button
            v-else
            class="tax-more"
            :disabled="busy || !!editing"
            :aria-label="'管理 ' + t.name"
            @click="
              anchor = $event.currentTarget as HTMLElement;
              menu = t;
            "
          >
            <Ellipsis />
          </button>
        </div>
      </template>
      <div
        v-if="sidebar"
        class="tax-line"
        :class="{ current: active === 'none' }"
      >
        <button class="tax-name" title="未分类" @click="emit('select', 'none')">
          <span>未分类</span><small>{{ unassigned }}</small>
        </button>
      </div>
      <p v-else-if="!rows.length && !editing">
        {{ query ? "没有匹配结果" : "暂无" + label }}
      </p>
      <button
        v-if="sidebar && !editing"
        class="add-category"
        :disabled="busy"
        @click="edit()"
      >
        <Plus />新增分类
      </button>
    </div>
    <p role="alert" v-if="error && !editing && !removing">{{ error }}</p>
    <Popup
      v-if="menu"
      :anchor="anchor"
      title="分类操作"
      @close="menu = undefined"
    >
      <button v-if="!dirty" @click="edit(menu)"><Pencil />重命名</button>
      <template v-if="!sidebar"
        ><button :disabled="rows[0]?.id === menu.id" @click="move(menu.id, 0)">
          置顶</button
        ><button
          :disabled="rows.at(-1)?.id === menu.id"
          @click="move(menu.id, rows.length - 1)"
        >
          置底
        </button>
        <button
          :disabled="rows[0]?.id === menu.id"
          @click="move(menu.id, rows.findIndex((t) => t.id === menu?.id) - 1)"
        >
          <ArrowUp />上移
        </button>
        <button
          :disabled="rows.at(-1)?.id === menu.id"
          @click="move(menu.id, rows.findIndex((t) => t.id === menu?.id) + 1)"
        >
          <ArrowDown />下移
        </button> </template
      ><button v-if="!dirty" @click="ask(menu)"><Trash2 />删除分类</button>
    </Popup>
    <Popup
      v-if="removing"
      :busy="busy"
      :title="'删除' + label"
      @close="
        removing = undefined;
        error = '';
      "
    >
      <p>
        删除「{{ removing.name }}」将影响
        {{ removing.dish_count }} 道菜。菜品和其他标签都会保留。
      </p>
      <label v-if="!tags && removing.dish_count"
        >转移到<select v-model="destination">
          <option value="">未分类</option>
          <option
            v-for="c in items.filter((t) => t.id !== removing?.id)"
            :key="c.id"
            :value="c.id"
          >
            {{ c.name }}
          </option>
        </select></label
      >
      <p v-if="error" role="alert">{{ error }}</p>
      <div class="actions">
        <button @click="removing = undefined" :disabled="busy">取消</button
        ><button class="accent" :disabled="busy" @click="remove">
          确认删除
        </button>
      </div>
    </Popup>
  </div>
</template>
