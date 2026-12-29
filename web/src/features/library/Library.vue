<script setup lang="ts">
defineOptions({ name: "RecipeLibrary" });
import {
  computed,
  ref,
  watch,
  toRef,
  onMounted,
  onBeforeUnmount,
  nextTick,
} from "vue";
import {
  BookOpen,
  FileText,
  Folder,
  Plus,
  Ellipsis,
  PanelLeft,
  Upload,
  Search,
  Tag,
  SlidersHorizontal,
  ChevronDown,
  ChevronUp,
  ArrowUpDown,
  List,
  LayoutGrid,
  X,
  Download,
  Check,
  Smartphone,
  Settings2,
} from "@lucide/vue";
import Avatar from "../account/MemberAvatar.vue";
import Bowls from "../../BrandBowls.vue";
import { request, type Profile } from "../account/api";
import type { Dish, Options, Summary, Taxon, Preview } from "../editor/types";
import type { Draft } from "../editor/drafts";
import { settings, picture, type Settings } from "../editor/settings";
import DishDrawer from "../editor/DishDrawer.vue";
import PhonePreview from "../editor/PhonePreview.vue";
import ExportDialog from "../exchange/ExportDialog.vue";
import ExchangePanel from "../exchange/ExchangePanel.vue";
import "../exchange/exchange.css";
import Popup from "./Popup.vue";
import DishEntry from "./DishEntry.vue";
import MenuOrder from "./MenuOrder.vue";
import type { Workspace } from "./menuOrder";
import Taxonomy from "./Taxonomy.vue";
import Picker from "./Picker.vue";
import { useCatalog, empty, affected, tint, type Change } from "./catalog";
const p = defineProps<{
  list: Summary[];
  options: Options;
  profile: Profile;
  drafts: Draft[];
  error: string;
  loading: boolean;
  active: boolean;
}>();
const emit = defineEmits<{
  open: [string];
  create: [string?];
  example: [];
  refresh: [];

  resume: [Draft];
  discard: [Draft];
  created: [keyof Options, Taxon];
}>();
const narrow = window.matchMedia("(max-width: 920px)");
const csrf = computed(() => p.profile.csrf_token);
const {
  context,
  query,
  tags,
  filter,
  sort,
  limit,
  batch,
  ranks,
  ordered,
  shown,
  clear,
  resort,
} = useCatalog(toRef(p, "list"));
const managing = ref(false),
  enabled = ref(false),
  taxDirty = ref(false);
function rank(w: Workspace) {
  ranks.value = new Map(w.groups.flatMap((g) => g.ids).map((id, i) => [id, i]));
}
watch([sort, () => p.list], async () => {
  if (sort.value === "菜单顺序")
    try {
      rank(await request<Workspace>("menu/order"));
    } catch (e) {
      sort.value = "最近编辑";
      failure.value = (e as Error).message;
    }
});
const incoming = ref(false),
  exporting = ref(false),
  fixed = ref<Summary[]>();
function imported(ids: string[]) {
  incoming.value = false;
  clear();
  navigate();
  batch.value = ids;
}
const search = ref<HTMLInputElement>(),
  scroll = ref<HTMLElement>();
const grid = ref(localStorage.getItem("tft.view") === "cards"),
  fold = ref(localStorage.getItem("tft.sidebar") === "closed"),
  mobile = ref(false);
watch(grid, (v) => localStorage.setItem("tft.view", v ? "cards" : "list"));
watch(fold, (v) => localStorage.setItem("tft.sidebar", v ? "closed" : "open"));
const category = computed(() =>
  p.options.categories.find((c) => c.id === context.value),
);
const unassigned = computed(() => p.list.filter((d) => !d.category).length);
const contextTitle = computed(() =>
  context.value === "none"
    ? "未分类"
    : context.value === "draft"
      ? "本机草稿"
      : category.value?.name,
);
const tones = computed(() => new Map(p.options.tags.map((t) => [t.id, t])));
const names = {
  listed: ["上架状态", "已上架", "已下架"],
  steps: ["菜谱", "有步骤", "待补菜谱"],
  image: ["图片", "有图片", "无图片"],
};
const fields = Object.keys(names) as (keyof typeof names)[];
const filtersActive = computed(
  () =>
    batch.value.length ||
    query.value ||
    tags.value.length ||
    Object.values(filter.value).some(Boolean),
);
const selected = ref<string[]>([]),
  last = ref(""),
  notice = ref(""),
  busy = ref(false),
  savingTaxon = ref(false);
function resetSelection() {
  selected.value = [];
  last.value = "";
}
const categoriesOpen = ref(true);
function toggleCategories() {
  if (context.value || batch.value.length) {
    categoriesOpen.value = true;
    navigate();
    return;
  }
  categoriesOpen.value = !categoriesOpen.value;
}
function navigate(id = "") {
  batch.value = [];
  context.value = id;
  mobile.value = false;
  resetSelection();
  notice.value = "";
}
watch(
  [context, query, tags, filter, batch],
  () => {
    resetSelection();
    notice.value = "";
    limit.value = 30;
    scroll.value?.scrollTo(0, 0);
  },
  { deep: true },
);
watch(
  () => p.options,
  () => {
    if (context.value && !contextTitle.value) navigate();
    if (tags.value.some((id) => !tones.value.has(id)))
      tags.value = tags.value.filter((id) => tones.value.has(id));
  },
);
watch(
  () => p.drafts.length,
  (n) => {
    if (!n && context.value === "draft") navigate();
  },
);
watch(shown, (rows) => {
  const ids = new Set(rows.map((d) => d.id));
  selected.value = selected.value.filter((id) => ids.has(id));
});
function select(i: number, shift: boolean) {
  const id = shown.value[i].id,
    a = shift ? shown.value.findIndex((d) => d.id === last.value) : -1,
    set = new Set(selected.value),
    remove = set.has(id);
  for (const d of a < 0
    ? [shown.value[i]]
    : shown.value.slice(Math.min(a, i), Math.max(a, i) + 1))
    if (remove) set.delete(d.id);
    else set.add(d.id);
  selected.value = [...set];
  last.value = id;
}
function selectAll() {
  if (selected.value.length === shown.value.length) resetSelection();
  else selected.value = shown.value.map((d) => d.id);
}
const panel = ref(""),
  anchor = ref<HTMLElement>(),
  row = ref<Summary>(),
  choice = ref<string[]>([]),
  temp = ref(empty()),
  mode = ref<"add" | "remove">("add"),
  failure = ref("");
const detail = ref<Dish>(),
  preview = ref<Preview>(),
  quick = ref(false);
function close() {
  taxDirty.value = false;
  panel.value = "";
  failure.value = "";
  anchor.value = undefined;
  row.value = undefined;
}
function show(title: string, event?: Event, d?: Summary) {
  anchor.value = event?.currentTarget as HTMLElement | undefined;
  row.value = d;
  failure.value = "";
  panel.value = title;
  temp.value = { ...filter.value };
  mode.value = "add";
  choice.value =
    title === "标签"
      ? [...tags.value]
      : title === "修改分类"
        ? d?.category
          ? [d.category.id]
          : []
        : (d?.tags.map((t) => t.id) ?? []);
}
function keydown(e: KeyboardEvent) {
  if (
    managing.value ||
    !p.active ||
    e.defaultPrevented ||
    document.querySelector("dialog[open]")
  )
    return;
  if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === "k") {
    e.preventDefault();
    if (context.value === "draft") navigate();
    mobile.value = false;
    nextTick(() => search.value?.focus());
  }
  if (e.key === "Escape" && !e.defaultPrevented) {
    if (mobile.value) mobile.value = false;
    else if (selected.value.length) resetSelection();
    else if (document.activeElement === search.value) query.value = "";
  }
}
function resized() {
  mobile.value = false;
}
onMounted(() => {
  request<{ features: string[] }>("instance")
    .then((r) => (enabled.value = r.features.includes("menu_order")))
    .catch(() => {});
  window.addEventListener("keydown", keydown);
  narrow.addEventListener("change", resized);
});
onBeforeUnmount(() => {
  window.removeEventListener("keydown", keydown);
  narrow.removeEventListener("change", resized);
});
async function run(fn: () => Promise<void>) {
  if (busy.value) return;
  busy.value = true;
  failure.value = "";
  notice.value = "";
  try {
    await fn();
  } catch (e) {
    failure.value = (e as Error).message;
  } finally {
    busy.value = false;
  }
}
const targets = computed(() =>
  row.value
    ? [row.value]
    : shown.value.filter((d) => selected.value.includes(d.id)),
);
function change(c: Change) {
  const items = targets.value
    .filter((d) => affected(d, c))
    .map(({ id, rev }) => ({ id, rev }));
  if (busy.value) return;
  if (!items.length) {
    notice.value = "没有需要修改的菜品";
    close();
    return;
  }
  if (
    !row.value &&
    !confirm(
      "确认" +
        {
          add: "添加标签",
          remove: "移除标签",
          category: "修改分类",
          set: "修改标签",
          listing: c.action === "listing" && c.is_listed ? "上架" : "下架",
        }[c.action] +
        "？将修改 " +
        items.length +
        " 道菜。",
    )
  )
    return;
  run(async () => {
    let count = 0;
    const failed: string[] = [];
    try {
      for (let i = 0; i < items.length; i += 500) {
        const result = await request<{
          affected_count: number;
          conflicts: string[];
        }>(
          "dishes/batch",
          "POST",
          { items: items.slice(i, i + 500), change: c },
          csrf.value,
        );
        count += result.affected_count;
        failed.push(...result.conflicts);
      }
    } catch (err) {
      if (items.length > 500) {
        emit("refresh");
        throw Error(
          "已确认更新 " +
            count +
            " 道菜，请核对刷新结果。" +
            (err as Error).message,
        );
      }
      throw err;
    }
    if (!row.value) {
      resetSelection();
      selected.value = failed;
    }
    notice.value = failed.length
      ? "已更新 " +
        count +
        " 道菜。以下菜品有新版本，请核对后重试：" +
        targets.value
          .filter((d) => failed.includes(d.id))
          .map((d) => d.name)
          .join("、")
      : "已更新 " + count + " 道菜";
    close();
    emit("refresh");
  });
}
function applyTags() {
  if (panel.value === "标签") {
    tags.value = choice.value;
    close();
  } else
    change({ action: row.value ? "set" : mode.value, tag_ids: choice.value });
}
function download(single = true) {
  fixed.value = single ? [...targets.value] : undefined;
  close();
  exporting.value = true;
}
function addSimple() {
  close();
  detail.value = undefined;
  quick.value = true;
}
function inspect(edit: boolean, id = row.value!.id) {
  run(async () => {
    const d = await request<Dish>("dishes/" + id);
    detail.value = d;
    if (edit) {
      close();
      quick.value = true;
    } else {
      preview.value = await request<Preview>(
        "recipe-previews",
        "POST",
        { markdown: d.recipe?.markdown ?? "# " + d.name },
        csrf.value,
      );
      show("手机预览");
    }
  });
}
function saveInfo(fields: Settings, _photos: unknown, simpleName: string) {
  run(async () => {
    const d = detail.value;
    const simple = !d || d.is_simple;
    await request(
      d ? "dishes/" + d.id : "dishes",
      d ? "PUT" : "POST",
      {
        ...fields,
        rev: d?.rev,
        is_simple: !!simple,
        markdown: simple
          ? "# " + simpleName
          : (d.recipe?.markdown ?? "# " + d.name),
      },
      csrf.value,
    );
    quick.value = false;
    emit("refresh");
  });
}
</script>
<template>
  <MenuOrder
    v-if="managing"
    :profile="profile"
    @close="managing = false"
    @saved="rank"
  />
  <div v-else class="library" :class="{ fold, mobile }">
    <button
      v-if="mobile"
      class="shade"
      aria-label="关闭侧栏"
      @click="mobile = false"
    />
    <aside :inert="busy">
      <button
        class="logo"
        @click="
          navigate();
          clear();
          sort = '最近编辑';
          resort();
        "
      >
        <Bowls />Table for Two<small>{{ profile.household.name }}</small>
      </button>
      <nav aria-label="菜品库">
        <div class="all-dishes" :class="{ current: !context }">
          <button
            class="nav-link"
            aria-controls="library-categories"
            :aria-expanded="categoriesOpen"
            @click="toggleCategories"
          >
            <BookOpen />全部菜品<ChevronDown class="category-arrow" /><small>{{
              list.length
            }}</small>
          </button>
          <button
            class="manage-categories"
            aria-label="管理分类"
            title="管理分类"
            @click="show('管理分类')"
          >
            <Ellipsis />
          </button>
        </div>
        <Taxonomy
          id="library-categories"
          v-show="categoriesOpen"
          sidebar
          :items="options.categories"
          :unassigned="unassigned"
          :active="context"
          :csrf="csrf"
          @select="navigate"
          @refresh="emit('refresh')"
          @busy="savingTaxon = $event"
        />
        <div v-if="drafts.length" class="draft-link">
          <button
            class="nav-link"
            :class="{ current: context === 'draft' }"
            @click="navigate('draft')"
          >
            <FileText />本机草稿<small>{{ drafts.length }}</small>
          </button>
        </div>
      </nav>
      <button
        class="user"
        @click="show('账号', $event)"
        :aria-expanded="panel === '账号'"
        aria-label="账号菜单"
      >
        <Avatar
          :id="profile.member.id"
          :preset="profile.member.avatar_preset"
          :photo="profile.member.avatar?.id"
        /><span
          >{{ profile.member.nickname
          }}<small>{{
            profile.member.is_admin ? "管理员" : "家庭成员"
          }}</small></span
        ><ChevronUp />
      </button>
    </aside>
    <div class="catalog" :inert="mobile || busy || savingTaxon">
      <div class="catalog-title line">
        <button
          aria-label="切换侧栏"
          @click="
            mobile = narrow.matches;
            if (!mobile) fold = !fold;
          "
        >
          <PanelLeft />
        </button>
        <h1>
          {{ context === "draft" ? "本机草稿" : "菜谱库"
          }}<small>{{
            context === "draft" ? drafts.length : ordered.length
          }}</small>
        </h1>
        <button
          class="bordered"
          aria-label="更多"
          @click="show('更多', $event)"
        >
          <Ellipsis />
        </button>
        <button
          class="accent"
          @click="emit('create', category?.id)"
          title="新建菜谱"
        >
          <Plus /><span>新建菜谱</span>
        </button>
      </div>
      <div v-if="error" class="line" role="alert">
        {{ error }}<button @click="emit('refresh')">重试</button>
      </div>
      <div v-if="context === 'draft'" class="recover">
        <div class="line" v-for="d in drafts" :key="d.key">
          <strong>{{
            d.text.split("\n")[0].replace(/^# +/, "").slice(0, 45) || "未命名"
          }}</strong><small>{{ new Date(d.time).toLocaleString() }}</small
          ><button @click="emit('resume', d)">恢复草稿</button
          ><button @click="emit('discard', d)">删除草稿</button>
        </div>
      </div>
      <template v-else>
        <div class="bar">
          <label
            ><Search /><input
              ref="search"
              type="search"
              v-model="query"
              placeholder="搜索菜名或食材"
              aria-label="搜索菜名或食材"
              title="Ctrl + K"
          /></label>
          <button class="bordered" @click="show('标签', $event)">
            <Tag />标签<ChevronDown />
          </button>
          <button class="bordered" @click="show('筛选', $event)">
            <SlidersHorizontal />筛选<ChevronDown />
          </button>
          <button
            class="bordered"
            :title="'排序 · ' + sort"
            @click="show('排序', $event)"
          >
            <ArrowUpDown />
          </button>
          <button
            title="列表视图"
            :class="{ current: !grid }"
            @click="grid = false"
          >
            <List />
          </button>
          <button
            title="卡片视图"
            :class="{ current: grid }"
            @click="grid = true"
          >
            <LayoutGrid />
          </button>
        </div>
        <div class="chosen" v-if="filtersActive || context">
          <button v-if="batch.length" @click="batch = []">
            本次导入 {{ batch.length }} 道<X />
          </button>
          <button v-if="context" @click="navigate()">
            {{ contextTitle }}<X />
          </button>
          <button
            v-for="t in options.tags.filter((i) => tags.includes(i.id))"
            :key="t.id"
            :style="tint(t)"
            @click="tags = tags.filter((id) => id !== t.id)"
          >
            {{ t.name }}<X />
          </button>
          <template v-for="k in fields" :key="k"
            ><button v-if="filter[k]" @click="filter[k] = ''">
              {{ names[k][filter[k] === "true" ? 1 : 2] }}<X /></button
          ></template>
          <button v-if="filtersActive" @click="clear">清空筛选</button>
        </div>
        <div
          v-if="notice || (!panel && !quick && failure)"
          role="status"
          class="line"
        >
          {{ notice || failure
          }}<button
            @click="
              notice = '';
              failure = '';
            "
          >
            <X />
          </button>
        </div>
        <div class="results" ref="scroll" :inert="loading">
          <div v-if="shown.length" class="tablehead" :class="{ compact: grid }">
            <input
              type="checkbox"
              aria-label="全选已加载菜品"
              title="全选已加载菜品"
              :checked="selected.length === shown.length"
              :indeterminate="
                !!selected.length && selected.length < shown.length
              "
              @change="selectAll"
            />
            <template v-if="!grid"
              ><span>菜品</span><span>分类</span><span>标签</span
              ><span>状态</span><span>操作</span></template
            ><span v-else>全选已加载菜品</span>
          </div>
          <div :class="{ cards: grid, selecting: selected.length }">
            <DishEntry
              v-for="(d, i) in shown"
              :key="d.id"
              :dish="d"
              :query="query"
              :grid="grid"
              :tones="tones"
              :checked="selected.includes(d.id)"
              @select="select(i, $event)"
              @open="d.is_simple ? inspect(true, d.id) : emit('open', d.id)"
              @menu="
                (title, e) => show(title, title === '大图' ? undefined : e, d)
              "
            />
          </div>
          <div v-if="!shown.length" class="empty">
            {{
              loading
                ? "正在读取菜谱…"
                : filtersActive || context
                  ? "没有符合条件的菜品"
                  : "从第一份菜谱开始"
            }}
            <button
              v-if="!list.length && !loading && !error"
              @click="emit('example')"
            >
              使用示例
            </button>
            <div
              v-if="
                !list.length && !loading && !error && !filtersActive && !context
              "
            >
              <button class="accent" @click="emit('create')">
                创建第一份菜谱
              </button>
              <button class="bordered" @click="incoming = true">
                从文件导入
              </button>
              <slot name="welcome" />
            </div>
          </div>
          <footer v-else>
            共 {{ ordered.length }} 道菜<button
              v-if="limit < ordered.length"
              @click="limit += 30"
            >
              加载更多<ChevronDown />
            </button>
          </footer>
        </div>
        <div class="bulk" v-if="selected.length">
          <strong>已选 {{ selected.length }} 道菜</strong>
          <button @click="show('修改分类', $event)"><Folder />修改分类</button>
          <button @click="show('管理所选标签', $event)"><Tag />管理标签</button>
          <button @click="show('上下架', $event)">上下架<ChevronDown /></button>
          <button @click="download()"><Download />导出</button>
          <button aria-label="退出选择" @click="resetSelection"><X /></button>
        </div>
      </template>
    </div>
    <Popup
      v-if="panel"
      :key="panel"
      :anchor="anchor"
      :title="panel"
      :wide="panel === '管理标签' || panel === '大图'"
      :busy="busy || savingTaxon"
      :dirty="
        taxDirty ||
        (panel === '编辑标签' &&
          choice.join() !== row?.tags.map((t) => t.id).join())
      "
      @close="close"
    >
      <div class="account" v-if="panel === '账号'"><slot :close="close" /></div>
      <template v-else-if="panel === '更多'">
        <button @click="addSimple" title="添加简单菜品">
          <Plus />简单菜品
        </button>
        <button
          @click="
            close();
            incoming = true;
          "
        >
          <Upload />导入菜谱
        </button>
        <button @click="download(false)"><Download />导出菜谱</button>
        <button
          @click="
            resort();
            emit('refresh');
            close();
          "
        >
          刷新菜谱库
        </button>
      </template>
      <template v-else-if="panel === '排序'"
        ><button
          v-for="s in [
            '最近编辑',
            '最近创建',
            '菜名 A–Z',
            '菜名 Z–A',
            ...(enabled ? ['菜单顺序'] : []),
          ]"
          :key="s"
          @click="
            sort = s;
            resort();
            close();
            scroll?.scrollTo(0, 0);
          "
        >
          {{ s }}<Check v-if="sort === s" /></button
        ><button
          v-if="enabled"
          @click="
            close();
            managing = true;
          "
        >
          <ArrowUpDown />调整菜单顺序
        </button></template
      >
      <template v-else-if="panel === '筛选'">
        <label v-for="k in fields" :key="k" class="line"
          >{{ names[k][0]
          }}<select v-model="temp[k]">
            <option value="">不限</option>
            <option value="true">{{ names[k][1] }}</option>
            <option value="false">{{ names[k][2] }}</option>
          </select></label
        >
        <div class="actions">
          <button @click="temp = empty()">重置</button
          ><button
            class="accent"
            @click="
              filter = temp;
              close();
            "
          >
            应用
          </button>
        </div>
      </template>
      <Taxonomy
        v-else-if="panel === '管理标签' || panel === '管理分类'"
        @dirty="taxDirty = $event"
        :tags="panel === '管理标签'"
        :items="panel === '管理标签' ? options.tags : options.categories"
        :csrf="csrf"
        @refresh="emit('refresh')"
        @busy="savingTaxon = $event"
      />
      <Picker
        v-else-if="panel === '修改分类'"
        category
        :items="options.categories"
        :csrf="csrf"
        v-model="choice"
        @choose="change({ action: 'category', category_id: choice[0] ?? null })"
        @created="emit('created', 'categories', $event)"
        @busy="savingTaxon = $event"
      />
      <template
        v-else-if="['标签', '编辑标签', '管理所选标签'].includes(panel)"
      >
        <div class="line" v-if="panel === '管理所选标签'">
          <button :class="{ current: mode === 'add' }" @click="mode = 'add'">
            添加标签</button
          ><button
            :class="{ current: mode === 'remove' }"
            @click="mode = 'remove'"
          >
            移除标签
          </button>
        </div>
        <div class="line" v-if="panel === '标签'">
          <strong>同时包含</strong
          ><button @click="show('管理标签')"><Settings2 />管理标签</button>
        </div>
        <Picker
          :items="options.tags"
          :csrf="csrf"
          v-model="choice"
          :filter="panel === '标签'"
          @created="emit('created', 'tags', $event)"
          @busy="savingTaxon = $event"
        />
        <div class="actions">
          <button @click="close">取消</button
          ><button
            class="accent"
            :disabled="busy || savingTaxon"
            @click="applyTags"
          >
            {{ panel === "标签" ? "应用" : "完成" }}
          </button>
        </div></template
      >
      <template v-else-if="panel === '上下架'">
        <button @click="change({ action: 'listing', is_listed: true })">
          上架<Check v-if="row?.is_listed" />
        </button>
        <button @click="change({ action: 'listing', is_listed: false })">
          下架<Check v-if="row && !row.is_listed" /></button
      ></template>
      <template v-else-if="panel === '菜品操作' && row">
        <button @click="inspect(true)"><Settings2 />编辑菜品信息</button
        ><button @click="inspect(false)"><Smartphone />查看手机预览</button>
        <button @click="download()"><Download />导出菜谱</button>
        <button
          @click="change({ action: 'listing', is_listed: !row.is_listed })"
        >
          {{ row.is_listed ? "下架" : "上架" }}
        </button>
      </template>
      <PhonePreview
        v-else-if="panel === '手机预览'"
        :fields="settings(detail)"
        :preview="preview"
        :options="options"
        status="已保存版本"
      />
      <img
        v-else-if="panel === '大图' && row"
        class="lightbox"
        :src="picture((row.cutout ?? row.cover)!.id, true)"
        :alt="row.name"
      />
      <p role="alert" v-if="failure">{{ failure }}</p>
    </Popup>
    <DishDrawer
      v-if="quick"
      :simple="!detail || detail.is_simple"
      quick
      :saving="busy"
      :failure="failure"
      :name="detail?.name ?? ''"
      :ingredients="detail?.main_ingredients ?? []"
      :has-steps="detail?.has_steps ?? false"
      @rename="
        quick = false;
        failure = '';
        if (detail) emit('open', detail.id);
      "
      :initial="
        detail
          ? settings(detail)
          : {
              ...settings(),
              category_id: category?.id ?? null,
              is_listed: true,
            }
      "
      :csrf="csrf"
      :options="options"
      @apply="saveInfo"
      @created="(kind, item) => emit('created', kind, item)"
      @cancel="
        quick = false;
        failure = '';
      "
    />
    <ExportDialog
      v-if="exporting"
      :all="list"
      :filtered="
        (filtersActive || context) && context !== 'draft' ? ordered : undefined
      "
      :fixed="fixed"
      :csrf="csrf"
      @close="exporting = false"
    />
    <ExchangePanel
      v-if="incoming"
      :csrf="csrf"
      @close="incoming = false"
      @changed="emit('refresh')"
      @view="imported"
    />
  </div>
</template>
