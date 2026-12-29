<script setup lang="ts">
import { computed } from "vue";
import { Utensils, Pencil, Ellipsis, ChevronDown, ZoomIn } from "@lucide/vue";
import { picture } from "../editor/settings";
import type { Summary, Taxon } from "../editor/types";
import { tint } from "./catalog";
const p = defineProps<{
  dish: Summary;
  grid: boolean;
  checked: boolean;
  query: string;
  tones: Map<string, Taxon>;
}>();
const emit = defineEmits<{
  select: [boolean];
  open: [];
  menu: [string, Event];
}>();
const image = computed(() => p.dish.cutout ?? p.dish.cover);
const count = computed(() => (p.grid ? 2 : 3));
function highlight(text: string) {
  const q = p.query.trim(),
    i = text.toLowerCase().indexOf(q.toLowerCase());
  return !q || i < 0
    ? [text]
    : [text.slice(0, i), text.slice(i, i + q.length), text.slice(i + q.length)];
}
const subtitle = computed(() => {
  const d = p.dish;
  const hit = d.ingredients.find(
    (s) =>
      p.query.trim() && s.toLowerCase().includes(p.query.trim().toLowerCase()),
  );
  return [...new Set([...(hit ? [hit] : []), ...d.main_ingredients])].join(
    "、",
  );
});
</script>
<template>
  <div
    class="dishline"
    :class="{ selected: checked }"
    @click="grid && emit('open')"
  >
    <input
      type="checkbox"
      :checked="checked"
      :aria-label="'选择 ' + dish.name"
      @click.stop="emit('select', $event.shiftKey)"
    />
    <button
      class="thumb"
      :class="{ transparent: dish.cutout }"
      :title="image ? '查看大图' : dish.is_simple ? '编辑菜品' : '编辑菜谱'"
      @click.stop="image && !grid ? emit('menu', '大图', $event) : emit('open')"
    >
      <img
        v-if="image"
        :src="picture(image.id)"
        loading="lazy"
        alt=""
      /><Utensils v-else />
    </button>
    <button
      v-if="grid && image"
      class="zoom"
      title="查看大图"
      @click.stop="emit('menu', '大图', $event)"
    >
      <ZoomIn />
    </button>
    <button class="row" :title="dish.name" @click.stop="emit('open')">
      <span
        ><strong
          ><template v-for="(v, i) in highlight(dish.name)" :key="i"
            ><mark v-if="i === 1">{{ v }}</mark
            ><template v-else>{{ v }}</template></template
          ></strong
        >
        <em v-if="!dish.is_simple && !dish.has_steps">待补菜谱</em></span
      >
      <small v-if="!grid" :title="subtitle"
        ><template v-for="(v, i) in highlight(subtitle)" :key="i"
          ><mark v-if="i === 1">{{ v }}</mark
          ><template v-else>{{ v }}</template></template
        ></small
      >
    </button>
    <button
      class="category"
      :title="dish.category?.name || '修改分类'"
      @click.stop="emit('menu', '修改分类', $event)"
    >
      <span>{{ dish.category?.name || "未分类" }}</span>
    </button>
    <button
      class="tags"
      :title="dish.tags.map((t) => t.name).join('、') || '添加标签'"
      @click.stop="emit('menu', '编辑标签', $event)"
    >
      <span
        class="pill"
        v-for="t in dish.tags.slice(0, count)"
        :key="t.id"
        :style="tint(tones.get(t.id) ?? t)"
        >{{ t.name }}</span
      >
      <small v-if="dish.tags.length > count"
        >+{{ dish.tags.length - count }}</small
      ><small v-if="!dish.tags.length">＋ 标签</small>
    </button>
    <button
      class="listing"
      :class="{ live: dish.is_listed }"
      :title="(dish.is_listed ? '下架 ' : '上架 ') + dish.name"
      @click.stop="emit('menu', '上下架', $event)"
    >
      {{ dish.is_listed ? "已上架" : "已下架" }}<ChevronDown />
    </button>
    <div class="tools-row">
      <button
        v-if="!grid"
        :title="'编辑 ' + dish.name"
        @click.stop="emit('open')"
      >
        <Pencil />
      </button>
      <button
        :title="'更多操作 ' + dish.name"
        @click.stop="emit('menu', '菜品操作', $event)"
      >
        <Ellipsis />
      </button>
    </div>
  </div>
</template>
