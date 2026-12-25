<script setup lang="ts">
import { computed, ref } from "vue";
import {
  Heart,
  Plus,
  Smartphone,
  List,
  LayoutGrid,
  Layers,
  Utensils,
  Pencil,
  Ellipsis,
} from "@lucide/vue";
import Popup from "../../library/Popup.vue";
import { picture, type Settings } from "../settings";
import { tint } from "../../library/catalog";
import type { Taxon } from "../types";
const p = defineProps<{
  fields: Settings;
  name: string;
  category: string;
  tags: Taxon[];
  ingredients: string[];
}>();
defineEmits<{ close: [] }>();
const tabs = [
  { name: "手机菜单", icon: Smartphone },
  { name: "Web 列表", icon: List },
  { name: "Web 卡片", icon: LayoutGrid },
];
const index = ref(0),
  actual = ref(false),
  id = computed(() => p.fields.cutout_id || p.fields.cover_id);
</script>
<template>
  <Popup title="菜品展示预览" wide class="showcase" @close="$emit('close')">
    <div class="show-tabs">
      <button
        v-for="(tab, i) in tabs"
        :key="i"
        :aria-pressed="index === i"
        @click="index = i"
      >
        <component :is="tab.icon" />{{ tab.name }}
      </button>
    </div>
    <div class="show-area" :class="{ phone: index === 0 }">
      <div
        class="show-item"
        :class="[
          { actual: index === 0 && actual },
          ['phone-item', 'list-item', 'card-item'][index],
        ]"
      >
        <div class="show-image">
          <img
            v-if="id"
            :src="picture(id)"
            :class="{ isolated: fields.cutout_id }"
            alt="菜品预览图"
          /><Utensils v-else />
        </div>
        <div class="show-name">
          <strong>{{ name || "未命名菜品" }}</strong><small
            v-if="index !== 2"
            >{{ ingredients.join(index ? "、" : " · ") }}</small
          >
        </div>
        <span v-if="index" class="show-cat">{{ category }}</span>
        <div class="show-tags">
          <span
            class="pill"
            v-for="t in tags.slice(0, index === 2 ? 2 : 3)"
            :key="t.id"
            :style="tint(t)"
            >{{ t.name }}</span
          >
          <small v-if="index && tags.length > (index === 2 ? 2 : 3)"
            >+{{ tags.length - (index === 2 ? 2 : 3) }}</small
          >
        </div>
        <div v-if="!index" class="show-icons"><Heart /><Plus /></div>
        <template v-else
          ><span class="listing" :class="{ live: fields.is_listed }">{{
            fields.is_listed ? "已上架" : "已下架"
          }}</span>
          <div class="show-edit"><Pencil v-if="index === 1" /><Ellipsis /></div
        ></template>
      </div>
    </div>
    <div class="line show-caption">
      <Layers />{{
        fields.cutout_id
          ? "当前使用透明图"
          : id
            ? "当前使用菜品封面"
            : "当前使用占位图"
      }}
      <label v-if="index === 0"
        ><input type="checkbox" v-model="actual" /> 实际尺寸</label
      >
      <span v-if="!index" class="listing" :class="{ live: fields.is_listed }">{{
        fields.is_listed ? "已上架" : "已下架"
      }}</span>
    </div>
    <p v-if="fields.summary" class="show-summary">{{ fields.summary }}</p>
    <div class="actions">
      <button class="accent" @click="$emit('close')">关闭</button>
    </div>
  </Popup>
</template>
