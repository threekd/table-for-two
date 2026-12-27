<script setup lang="ts">
import {
  ref,
  computed,
  watch,
  onMounted,
  onBeforeUnmount,
  nextTick,
} from "vue";
import {
  ArrowLeft,
  ArrowUp,
  ArrowDown,
  ArrowUpToLine,
  ArrowDownToLine,
  GripVertical,
  Eye,
  Undo2,
  Redo2,
  ChevronDown,
  ChevronRight,
  Ellipsis,
  Utensils,
  Info,
} from "@lucide/vue";
import { ApiError, request, type Profile } from "../account/api";
import { picture } from "../editor/settings";
import Popup from "./Popup.vue";
import { useOrder, type Workspace, type Group } from "./menuOrder";
import "./menuOrder.css";
const p = defineProps<{ profile: Profile }>();
const emit = defineEmits<{ close: []; saved: [Workspace] }>();
const {
  groups,
  changed,
  dirty,
  move,
  reset,
  step,
  apply,
  undoStack,
  redoStack,
} = useOrder();
const state = ref<Workspace>(),
  busy = ref(false),
  error = ref(""),
  conflict = ref(false),
  notice = ref(""),
  dialog = ref(""),
  preview = ref(false);
const rail = ref<HTMLElement>(),
  list = ref<HTMLElement>(),
  active = ref(-1),
  fold = ref(new Set<number>());
const more = ref<{ anchor: HTMLElement; i: number; j: number; id: string }>(),
  drag = ref<{ i: number; id: string }>(),
  mark = ref(-1);
const cacheKey =
  "menu-order:" + p.profile.household.instance_key + ":" + p.profile.member.id;
const foods = computed(() => new Map(state.value?.items.map((i) => [i.id, i])));
const visible = computed(() =>
  groups.value
    .map((g, i) => ({
      ...g,
      i,
      title: state.value?.categories[i]?.name ?? "未分类",
      live: g.ids.filter((id) => foods.value.get(id)?.is_listed),
    }))
    .filter((g) =>
      preview.value ? g.live.length : g.category_id || g.ids.length,
    ),
);
const total = computed(() =>
  visible.value.reduce(
    (n, g) => n + (preview.value ? g.live : g.ids).length,
    0,
  ),
);
function clear() {
  try {
    sessionStorage.removeItem(cacheKey);
  } catch {
    /* storage disabled */
  }
}
watch(
  groups,
  () => {
    if (!state.value) return;
    if (!dirty.value) return clear();
    try {
      sessionStorage.setItem(cacheKey, JSON.stringify(changed.value));
    } catch {
      error.value = "无法暂存，请在刷新前保存";
    }
  },
  { flush: "sync" },
);
const read = () => request<Workspace>("menu/order");
async function load() {
  busy.value = true;
  try {
    const data = await read();
    let drafts: Group[] = [];
    try {
      drafts = JSON.parse(sessionStorage.getItem(cacheKey) ?? "[]");
    } catch {
      clear();
    }
    state.value = data;
    reset(data.groups);
    error.value = "";
    conflict.value = false;
    if (drafts.length) {
      const restored = data.groups.map(
        (g) => drafts.find((d) => d.category_id === g.category_id) ?? g,
      );
      if (
        drafts.every((d) =>
          data.groups.some(
            (g) =>
              g.category_id === d.category_id &&
              g.order_version === d.order_version &&
              g.ids.length === d.ids.length &&
              new Set(d.ids).size === d.ids.length &&
              d.ids.every((id) => g.ids.includes(id)),
          ),
        )
      ) {
        apply(restored);
        notice.value = "已恢复上次未保存的顺序";
      } else
        error.value = "菜单已改变，上次的草稿无法直接恢复，当前展示最新顺序。";
    }
  } catch (e) {
    error.value = (e as Error).message;
  } finally {
    busy.value = false;
  }
}
function accepted(data: Workspace) {
  state.value = data;
  reset(data.groups);
  clear();
  emit("saved", data);
  notice.value = "菜单顺序已保存";
  conflict.value = false;
  error.value = "";
}
async function save() {
  if (!dirty.value || busy.value) return;
  busy.value = true;
  error.value = "";
  const edits = changed.value;
  try {
    accepted(
      await request<Workspace>(
        "menu/order",
        "PUT",
        { groups: edits },
        p.profile.csrf_token,
      ),
    );
  } catch (e) {
    error.value = (e as Error).message;
    conflict.value = e instanceof ApiError && e.status === 409;
    if (!(e instanceof ApiError) || e.status >= 500 || !e.status) {
      try {
        const latest = await read();
        if (
          edits.every((g) =>
            latest.groups.some(
              (t) =>
                t.category_id === g.category_id &&
                g.ids.join() === t.ids.join(),
            ),
          )
        )
          accepted(latest);
        else if (
          edits.some(
            (g) =>
              !latest.groups.some(
                (t) =>
                  t.category_id === g.category_id &&
                  t.order_version === g.order_version,
              ),
          )
        )
          conflict.value = true;
        else error.value = "尚未保存，修改已保留，请重试";
      } catch {
        error.value = "保存结果待确认，请在恢复连接后重试";
      }
    }
  } finally {
    busy.value = false;
  }
}
function leave(reload = false) {
  if (busy.value) return;
  if (dirty.value)
    dialog.value = reload ? "重新加载最新顺序？" : "放弃本次排序？";
  else if (reload) load();
  else emit("close");
}
function discard() {
  clear();
  if (dialog.value.startsWith("重新")) load();
  else emit("close");
  dialog.value = "";
}
function jump(i: number) {
  fold.value.delete(i);
  active.value = i;
  nextTick(() => {
    if (list.value)
      list.value.scrollTop =
        i < 0 ? 0 : (document.getElementById("mo" + i)?.offsetTop ?? 0);
  });
}
function follow() {
  const el = list.value;
  if (!el) return;
  let idx = -1;
  for (const child of el.children)
    if ((child as HTMLElement).offsetTop <= el.scrollTop + 2)
      idx = Number((child as HTMLElement).dataset.index);
  if (
    el.scrollHeight > el.clientHeight &&
    el.scrollTop + el.clientHeight >= el.scrollHeight - 1
  )
    idx = visible.value.at(-1)?.i ?? -1;
  if (active.value !== idx) {
    active.value = idx;
    rail.value
      ?.querySelector('[data-nav="' + idx + '"]')
      ?.scrollIntoView({ block: "nearest" });
  }
}
function over(e: DragEvent, i: number, j: number) {
  if (!drag.value) return;
  if (i !== drag.value.i) {
    mark.value = -1;
    notice.value = "只能在同一分类内排序，修改分类请返回菜谱库";
    return;
  }
  e.preventDefault();
  const r = (e.currentTarget as HTMLElement).getBoundingClientRect();
  mark.value = j + Number(e.clientY > r.top + r.height / 2);
  notice.value = "";
}
function drop(i: number) {
  const d = drag.value;
  if (d && d.i === i && mark.value >= 0)
    move(
      i,
      d.id,
      mark.value - Number(groups.value[i].ids.indexOf(d.id) < mark.value),
    );
  finish();
}
function finish() {
  drag.value = undefined;
  mark.value = -1;
  notice.value = "";
}
function quick(to: number) {
  if (more.value) move(more.value.i, more.value.id, to);
  more.value = undefined;
}
function key(e: KeyboardEvent) {
  if (busy.value || dialog.value || more.value) return;
  if (e.key === "Escape") {
    if (preview.value) preview.value = false;
    else leave();
  }
  const k = e.key.toLowerCase();
  if (!preview.value && (e.metaKey || e.ctrlKey) && ["y", "z"].includes(k)) {
    e.preventDefault();
    step(k === "y" || e.shiftKey);
  }
}
watch(groups, () => (notice.value = ""), { flush: "sync" });
onMounted(() => {
  load();
  window.addEventListener("keydown", key);
});
onBeforeUnmount(() => window.removeEventListener("keydown", key));
</script>
<template>
  <div class="menu-work" :inert="busy">
    <header>
      <button @click="leave()"><ArrowLeft />菜谱库</button>
      <h2>{{ preview ? "菜单预览" : "调整菜单顺序" }}</h2>
      <small v-if="dirty">● 未保存</small><span style="flex: 1" />
      <template v-if="!preview"
        ><button :disabled="!undoStack.length" @click="step()">
          <Undo2 />撤销</button
        ><button :disabled="!redoStack.length" @click="step(true)">
          <Redo2 />重做
        </button></template
      >
      <button
        class="outline"
        @click="
          preview = !preview;
          fold.clear();
          jump(-1);
        "
      >
        <Eye />{{ preview ? "返回排序" : "预览菜单" }}
      </button>
      <template v-if="!preview"
        ><button class="outline" @click="leave()">取消</button
        ><button class="accent" :disabled="!dirty || conflict" @click="save">
          {{ busy ? "处理中…" : "保存排序" }}
        </button></template
      >
    </header>
    <nav ref="rail">
      <b>菜品分类</b
      ><button :class="{ picked: active === -1 }" @click="jump(-1)">
        全部分类<small>{{ total }}</small>
      </button>
      <button
        v-for="g in visible"
        :key="g.i"
        :data-nav="g.i"
        :class="{ picked: active === g.i }"
        @click="jump(g.i)"
      >
        {{ g.title }}<small>{{ preview ? g.live.length : g.ids.length }}</small>
      </button>
      <p><Info />保存后，家庭成员刷新 App 即可看到新顺序。</p>
    </nav>
    <div class="mo-main">
      <div class="mo-guide">
        <GripVertical />{{
          preview ? "仅展示已上架菜品" : "拖动菜品调整同一分类内的顺序"
        }}<span style="flex: 1" /><button @click="fold.clear()">全部展开</button
        ><button @click="fold = new Set(visible.map((g) => g.i))">
          全部收起
        </button>
      </div>
      <div v-if="notice || error || conflict" role="status">
        {{ conflict ? "菜单已发生变化，本次修改已保留。" : error || notice
        }}<button v-if="error || conflict" @click="leave(true)">
          重新加载
        </button>
      </div>
      <div class="mo-list" ref="list" @scroll="follow">
        <div
          v-for="g in visible"
          :id="'mo' + g.i"
          :key="g.i"
          :data-index="g.i"
          class="mo-group"
        >
          <button
            class="mo-heading"
            @click="fold.has(g.i) ? fold.delete(g.i) : fold.add(g.i)"
          >
            <ChevronRight v-if="fold.has(g.i)" /><ChevronDown v-else />{{
              g.title
            }}<small>{{
              preview
                ? g.live.length + " 道"
                : g.ids.length + " 道　·　已上架 " + g.live.length + " 道"
            }}</small>
          </button>
          <template v-if="!fold.has(g.i)">
            <p v-if="!g.ids.length">暂无菜品</p>
            <div
              v-for="(id, j) in preview ? g.live : g.ids"
              :key="id"
              class="mo-dish"
              :class="{
                before: drag?.i === g.i && mark === j,
                after:
                  drag?.i === g.i && mark === g.ids.length && j === mark - 1,
                held: drag?.id === id,
              }"
              @dragover="over($event, g.i, j)"
              @drop.prevent="drop(g.i)"
            >
              <span
                v-if="!preview"
                draggable="true"
                @dragstart="
                  drag = { i: g.i, id };
                  $event.dataTransfer?.setData('text/plain', id);
                "
                @dragend="finish"
                ><GripVertical
              /></span>
              <img
                v-if="foods.get(id)?.cutout_id || foods.get(id)?.cover_id"
                :src="
                  picture(
                    foods.get(id)?.cutout_id || foods.get(id)?.cover_id || '',
                  )
                "
                loading="lazy"
                alt=""
                :class="{ cut: foods.get(id)?.cutout_id }"
              />
              <div v-else class="mo-none"><Utensils /></div>
              <span>{{ foods.get(id)?.name }}</span><small
                v-if="!foods.get(id)?.is_listed"
                >已下架</small
              >
              <button
                v-if="!preview"
                :aria-label="'移动 ' + foods.get(id)?.name"
                @click="
                  more = {
                    i: g.i,
                    j,
                    id,
                    anchor: $event.currentTarget as HTMLElement,
                  }
                "
              >
                <Ellipsis />
              </button></div
          ></template>
        </div>
        <p v-if="!visible.length">{{ busy ? "正在读取菜单…" : "暂无菜品" }}</p>
      </div>
    </div>
    <Popup
      v-if="more"
      title="移动菜品"
      :anchor="more.anchor"
      @close="more = undefined"
    >
      <button :disabled="!more.j" @click="quick(0)">
        <ArrowUpToLine />置顶
      </button>
      <button :disabled="!more.j" @click="quick(more.j - 1)">
        <ArrowUp />上移
      </button>
      <button
        :disabled="more.j === groups[more.i].ids.length - 1"
        @click="quick(more.j + 1)"
      >
        <ArrowDown />下移
      </button>
      <button
        :disabled="more.j === groups[more.i].ids.length - 1"
        @click="quick(groups[more.i].ids.length - 1)"
      >
        <ArrowDownToLine />置底
      </button></Popup
    >
    <Popup v-if="dialog" :title="dialog" @close="dialog = ''"
      ><p>未保存的菜单顺序将丢失。</p>
      <div class="actions">
        <button @click="dialog = ''">继续调整</button
        ><button class="accent" @click="discard">放弃修改</button>
      </div></Popup
    >
  </div>
</template>
