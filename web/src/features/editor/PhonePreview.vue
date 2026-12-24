<script setup lang="ts">
import type { Preview } from "./types";
import { Smartphone } from "@lucide/vue";
import { picture, type Settings } from "./settings";
import type { Options } from "./types";
defineProps<{
  fields?: Settings;
  options?: Options;
  preview?: Preview;
  status: string;
}>();
</script>
<template>
  <div class="preview">
    <div class="tools">
      <Smartphone /><strong>手机预览</strong><span>{{ status }}</span>
    </div>
    <div class="paper-scroll">
      <article class="paper" v-if="preview">
        <h2>
          <mark>{{ preview.name || "未命名菜谱" }}</mark>
        </h2>
        <div v-if="fields" class="peek">
          <img
            v-if="fields.cutout_id || fields.cover_id"
            :src="picture((fields.cutout_id || fields.cover_id)!)"
            :class="{ cutout: fields.cutout_id }"
            alt="菜品预览"
          />
          <div>
            {{
              [
                options?.categories.find((t) => t.id === fields?.category_id)
                  ?.name,
                fields.flavor,
                ...(options?.tags
                  .filter((t) => fields?.tag_ids.includes(t.id))
                  .map((t) => t.name) ?? []),
              ]
                .filter(Boolean)
                .join(" · ")
            }}
            <p>{{ fields.summary }}</p>
          </div>
        </div>
        <div
          v-for="(issue, i) in preview.issues"
          :key="i"
          :class="issue.severity"
        >
          {{ issue.line ? "第 " + issue.line + " 行 · " : ""
          }}{{ issue.message }}
        </div>
        <details open v-if="preview.content.ingredient_groups.length">
          <summary>食材清单</summary>
          <div v-for="(group, i) in preview.content.ingredient_groups" :key="i">
            <h4>
              <mark>{{ group.title }}</mark>
            </h4>
            <div class="ingredients">
              <div v-for="(item, j) in group.items" :key="j">
                {{ item.name }} <b>{{ item.amount }}</b>
              </div>
            </div>
          </div>
        </details>
        <details open v-if="preview.content.preparation.length">
          <summary>备菜</summary>
          <label v-for="(s, i) in preview.content.preparation" :key="i"
            ><input type="checkbox" />{{ s.title }} {{ s.text }}</label
          >
        </details>
        <details open v-if="preview.content.steps.length">
          <summary>做法</summary>
          <div class="step" v-for="(s, i) in preview.content.steps" :key="i">
            <span>{{ i + 1 }}</span>
            <div>
              <strong v-if="s.title">{{ s.title }}</strong>
              <div v-if="s.amounts.length" class="amounts">
                <span v-for="(a, k) in s.amounts" :key="k"
                  >{{ a.name }} <em>{{ a.amount }}</em></span
                >
              </div>
              <div class="prose">{{ s.text }}</div>
            </div>
          </div>
        </details>
        <details open v-if="preview.content.tips.length">
          <summary>小贴士</summary>
          <div v-for="(tip, i) in preview.content.tips" :key="i">
            · {{ tip }}
          </div>
        </details>
        <details open v-if="preview.content.sources.length">
          <summary>参考资料</summary>
          <a
            v-for="(s, i) in preview.content.sources"
            :key="i"
            :href="s.url"
            target="_blank"
            rel="noopener noreferrer"
            >{{ s.title || s.url }} ↗</a
          >
        </details>
        <div v-for="(s, i) in preview.content.extra_sections" :key="i">
          <h4>{{ s.title }}</h4>
          <div class="prose">{{ s.markdown }}</div>
        </div>
      </article>
    </div>
  </div>
</template>
