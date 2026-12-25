<script setup lang="ts">
import { computed, ref, watch } from "vue";
import type { Preview, Options } from "./types";
import {
  Smartphone,
  Link2,
  Unlink,
  Maximize,
  Minimize,
  Pencil,
} from "@lucide/vue";
import Bowls from "../../BrandBowls.vue";
import type { Settings } from "./settings";
const p = defineProps<{
  fields?: Settings;
  options?: Options;
  preview?: Preview;
  status: string;
  editing?: boolean;
  sync?: boolean;
  expanded?: boolean;
  active?: string;
  follow?: boolean;
}>();
const emit = defineEmits<{ jump: [number]; pause: []; sync: []; expand: [] }>();
const pane = ref<HTMLElement>();
const info = computed(() =>
  [
    p.options?.categories.find((t) => t.id === p.fields?.category_id)?.name,
    p.fields?.flavor,
    ...(p.options?.tags
      .filter((t) => p.fields?.tag_ids.includes(t.id))
      .map((t) => t.name) ?? []),
  ]
    .filter(Boolean)
    .join(" · "),
);
function attrs(key: string) {
  const line = p.preview?.lines?.[key];
  return {
    "data-block": key,
    class: { matched: p.active === key },
    ...(line && p.editing ? { "data-source": line } : {}),
  };
}
function jump(e: MouseEvent) {
  const target = e.target as HTMLElement;
  if (target.closest("a,input,label,summary") && !target.closest("button"))
    return;
  const line = target.closest<HTMLElement>("[data-source]")?.dataset.source;
  if (line) emit("jump", Number(line));
}
watch(
  () => [p.active, p.follow, p.sync, p.preview],
  () => {
    if (!p.sync || !p.follow || !pane.value || !p.active) return;
    const el = pane.value.querySelector<HTMLElement>(
      '[data-block="' + p.active + '"]',
    );
    if (!el || !el.offsetHeight) return;
    const rect = el.getBoundingClientRect(),
      bounds = pane.value.getBoundingClientRect();
    if (rect.top < bounds.top + 4 || rect.bottom > bounds.bottom - 4)
      pane.value.scrollTop += rect.top - bounds.top - bounds.height * 0.28;
  },
  { flush: "post" },
);
</script>
<template>
  <div class="preview">
    <div class="tools">
      <Smartphone /><strong>手机预览</strong>
      <template v-if="editing"
        ><button class="sync" :aria-pressed="sync" @click="emit('sync')">
          <Link2 v-if="sync" /><Unlink v-else />同步滚动</button
        ><button
          class="expand"
          :title="expanded ? '恢复双栏' : '展开预览'"
          @click="emit('expand')"
        >
          <Minimize v-if="expanded" /><Maximize v-else /></button
      ></template>
      <span v-else>{{ status }}</span>
    </div>
    <div
      ref="pane"
      class="paper-scroll"
      @wheel="emit('pause')"
      @touchstart="emit('pause')"
      @pointerdown="emit('pause')"
    >
      <article class="paper" v-if="preview" @click="jump">
        <Bowls class="paper-brand" />
        <h2 v-bind="attrs('title')">
          <mark>{{ preview.name || "未命名菜谱" }}</mark>
        </h2>
        <div class="peek" v-if="info || fields?.summary">
          {{ info }}
          <p v-if="fields?.summary">{{ fields.summary }}</p>
        </div>
        <template v-if="!editing"
          ><div
            v-for="(issue, i) in preview.issues"
            :key="i"
            :class="issue.severity"
          >
            {{ issue.line ? "第 " + issue.line + " 行 · " : ""
            }}{{ issue.message }}
          </div></template
        >
        <details open v-if="preview.content.ingredient_groups.length">
          <summary v-bind="attrs('ingredients')">食材清单</summary>
          <div
            class="groups"
            :class="{
              paired:
                preview.content.ingredient_groups.length === 2 &&
                preview.content.ingredient_groups.every(
                  (g) =>
                    g.items.length <= 5 &&
                    g.items.every((t) => t.raw.length <= 12),
                ),
            }"
          >
            <div
              v-for="(group, i) in preview.content.ingredient_groups"
              :key="i"
            >
              <h4 v-bind="attrs('group-' + i)">
                <mark>{{ group.title }}</mark>
              </h4>
              <div class="ingredients">
                <div
                  v-for="(item, j) in group.items"
                  :key="j"
                  v-bind="attrs('item-' + i + '-' + j)"
                  :class="{ long: item.raw.length > 12 }"
                >
                  {{ item.name }} <b>{{ item.amount }}</b>
                </div>
              </div>
            </div>
          </div>
        </details>
        <details open v-if="preview.content.preparation.length">
          <summary v-bind="attrs('preparation')">备菜</summary>
          <div
            v-for="(s, i) in preview.content.preparation"
            :key="i"
            v-bind="attrs('preparation-' + i)"
            class="prep"
          >
            <input type="checkbox" :aria-label="'备菜 ' + (i + 1)" /><span
              >{{ s.title }} {{ s.text }}</span
            >
          </div>
        </details>
        <details open v-if="preview.content.steps.length">
          <summary v-bind="attrs('steps')">做法</summary>
          <div
            class="step"
            v-for="(s, i) in preview.content.steps"
            :key="i"
            v-bind="attrs('steps-' + i)"
          >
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
            <button v-if="editing" :title="'定位第 ' + (i + 1) + ' 步'">
              <Pencil />
            </button>
          </div>
        </details>
        <details open v-if="preview.content.tips.length">
          <summary v-bind="attrs('tips')">小贴士</summary>
          <div
            v-for="(tip, i) in preview.content.tips"
            :key="i"
            v-bind="attrs('tips-' + i)"
          >
            · {{ tip }}
          </div>
        </details>
        <details open v-if="preview.content.sources.length">
          <summary v-bind="attrs('sources')">参考资料</summary>
          <div
            v-for="(s, i) in preview.content.sources"
            :key="i"
            v-bind="attrs('sources-' + i)"
            class="source-link"
          >
            <a :href="s.url" target="_blank" rel="noopener noreferrer"
              >{{ s.title || s.url }} ↗</a
            ><button v-if="editing" title="定位链接"><Pencil /></button>
          </div>
        </details>
        <div
          v-for="(s, i) in preview.content.extra_sections"
          :key="i"
          v-bind="attrs('extra-' + i)"
        >
          <h4>{{ s.title }}</h4>
          <div class="prose">{{ s.markdown }}</div>
        </div>
      </article>
      <p v-else>{{ status }}</p>
    </div>
  </div>
</template>
