<script setup lang="ts">
defineOptions({ name: "RecipeLibrary" });
import { computed, ref, watch } from "vue";
import { Search, Utensils, Pencil, LayoutGrid, List } from "@lucide/vue";
import type { Summary, Options } from "../editor/types";
import { picture } from "../editor/settings";
import { request } from "../account/api";
const props = defineProps<{
  list: Summary[];
  options: Options;
  csrf: string;
  loading: boolean;
  more: boolean;
}>();
const emit = defineEmits<{
  open: [string];
  example: [];
  more: [];
  refresh: [];
  lock: [boolean];
}>();
const filters = defineModel<Record<string, string>>({ required: true });
const selected = ref<string[]>([]),
  grid = ref(false),
  busy = ref(false),
  notice = ref("");
const filtered = computed(() => Object.values(filters.value).some((v) => v));
watch(
  () => props.list,
  () => {
    selected.value = selected.value.filter((id) =>
      props.list.some((i) => i.id === id),
    );
  },
);
watch(
  filters,
  () => {
    selected.value = [];
    notice.value = "";
  },
  { deep: true },
);
async function listing(rows: Summary[], state: boolean) {
  if (busy.value) return;
  busy.value = true;
  emit("lock", true);
  const failed: string[] = [];
  let done = 0;
  try {
    for (const d of rows) {
      try {
        await request(
          "dishes/" + d.id + "/listing",
          "PATCH",
          { rev: d.rev, is_listed: state },
          props.csrf,
        );
        done++;
      } catch (e) {
        failed.push(d.name + " · " + (e as Error).message);
      }
    }
    notice.value =
      "已" +
      (state ? "上架" : "下架") +
      " " +
      done +
      " 道菜" +
      (failed.length ? "。未完成：" + failed.join("、") : "");
    selected.value = [];
    emit("refresh");
  } finally {
    busy.value = false;
    emit("lock", false);
  }
}
</script>
<template>
  <div class="library">
    <div class="filters">
      <label
        ><Search /><input
          type="search"
          placeholder="搜索菜名或食材"
          aria-label="搜索菜名或食材"
          v-model="filters.q"
      /></label>
      <select v-model="filters.category_id" aria-label="筛选分类">
        <option value="">全部分类</option>
        <option value="unassigned">未分类</option>
        <option v-for="t in options.categories" :key="t.id" :value="t.id">
          {{ t.name }}
        </option>
      </select>
      <select v-model="filters.tag_id" aria-label="筛选标签">
        <option value="">全部标签</option>
        <option v-for="t in options.tags" :key="t.id" :value="t.id">
          {{ t.name }}
        </option>
      </select>
      <select v-model="filters.is_listed" aria-label="上架状态">
        <option value="">上架状态</option>
        <option value="true">已上架</option>
        <option value="false">已下架</option>
      </select>
      <select v-model="filters.has_steps" aria-label="菜谱完整度">
        <option value="">全部进度</option>
        <option value="true">有步骤</option>
        <option value="false">待补菜谱</option>
      </select>
      <div class="view">
        <button title="列表" :class="{ active: !grid }" @click="grid = false">
          <List /></button
        ><button title="网格" :class="{ active: grid }" @click="grid = true">
          <LayoutGrid />
        </button>
      </div>
    </div>
    <div class="line selection" v-if="selected.length">
      <strong>已选 {{ selected.length }} 道</strong>
      <button
        v-for="state in [true, false]"
        :key="String(state)"
        :disabled="busy || loading"
        @click="
          listing(
            list.filter((t) => selected.includes(t.id)),
            state,
          )
        "
      >
        批量{{ state ? "上架" : "下架" }}
      </button>
      <button @click="selected = []" :disabled="busy">取消选择</button>
    </div>
    <div v-if="notice" role="status">{{ notice }}</div>
    <div class="intro" v-if="!list.length && !filtered && !loading">
      <Utensils />
      <div>
        <h2>洋葱炒鸡蛋</h2>
        <p>用示例试试 Markdown 录入，保存后即可在手机查阅。</p>
      </div>
      <button @click="emit('example')">使用示例</button>
    </div>
    <div v-if="!list.length" class="blank">
      {{
        loading
          ? "正在加载…"
          : filtered
            ? "没有匹配的菜品"
            : "还没有菜谱，试着记录第一道菜吧。"
      }}
    </div>
    <template v-else>
      <div class="dishline tablehead" :class="{ compact: grid }">
        <input
          type="checkbox"
          aria-label="全选已加载菜品"
          :checked="selected.length === list.length"
          :indeterminate="!!selected.length && selected.length < list.length"
          @change="
            selected =
              selected.length === list.length ? [] : list.map((i) => i.id)
          "
        />
        <strong>菜品</strong><span>分类</span><span>标签</span><span>状态</span
        ><span>编辑</span>
      </div>
      <div :class="{ cards: grid }">
        <div v-for="item in list" :key="item.id" class="dishline">
          <input
            type="checkbox"
            :aria-label="'选择 ' + item.name"
            :value="item.id"
            v-model="selected"
            :disabled="busy"
          />
          <button
            class="row"
            @click="emit('open', item.id)"
            :disabled="busy || loading"
          >
            <img
              v-if="item.cutout || item.cover"
              :src="picture((item.cutout || item.cover)!.id)"
              :class="{ cutout: item.cutout }"
              alt=""
              loading="lazy"
            />
            <i v-else><Utensils /></i>
            <strong
              >{{ item.name }}<small v-if="!item.has_steps">待补菜谱</small
              ><small v-else>{{
                item.main_ingredients.join(" · ")
              }}</small></strong
            >
          </button>
          <span>{{ item.category?.name || "未分类" }}</span>
          <div class="chips">
            <span
              class="pill"
              v-for="t in item.tags"
              :key="t.id"
              :data-tone="Number(t.id) % 4"
              >{{ t.name }}</span>{{ item.tags.length ? "" : "—" }}
          </div>
          <button
            class="listing"
            :disabled="loading || busy"
            :class="{ live: item.is_listed }"
            :title="(item.is_listed ? '下架 ' : '上架 ') + item.name"
            @click="listing([item], !item.is_listed)"
          >
            {{ item.is_listed ? "已上架" : "已下架" }}
          </button>
          <button
            :title="'编辑 ' + item.name"
            :disabled="busy || loading"
            @click="emit('open', item.id)"
          >
            <Pencil />
          </button>
        </div>
      </div>
    </template>
    <div class="line listfoot">
      <strong>{{ more ? "已加载" : "共" }} {{ list.length }} 道菜</strong
      ><button v-if="more" :disabled="busy || loading" @click="emit('more')">
        加载更多</button
      ><button
        v-if="filtered"
        @click="Object.keys(filters).forEach((k) => (filters[k] = ''))"
      >
        清空筛选
      </button>
    </div>
  </div>
</template>
