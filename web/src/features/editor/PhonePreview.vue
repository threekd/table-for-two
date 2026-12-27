<script setup lang="ts">
import { computed, ref, watch } from "vue";
import type { Preview, Options, Step } from "./types";
import {
  Smartphone,
  ChevronDown,
  ExternalLink,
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
const checked = ref<number[]>([]);
watch(
  () => JSON.stringify([p.preview?.name, p.preview?.content.preparation]),
  () => {
    checked.value = [];
  },
);
const count = computed(() =>
  p.preview?.content.ingredient_groups.reduce(
    (sum, g) => sum + g.items.length,
    0,
  ),
);
const groups = computed(() =>
  p.preview?.content.ingredient_groups.map((group) => ({
    title: group.title,
    items: group.items.map(({ raw, name, amount }) => {
      const norm = (s: string) => s.replace(/[\s\-：:]/g, "");
      if (!name || !amount || norm(raw) !== norm(name + amount))
        return { name: raw };
      const match = amount.match(/^(.+?)\s*[（(]([^()（）]+)[）)]\s*$/);
      const note =
        match && (match[2].length > 6 || !/\d/.test(match[2]))
          ? match[2]
          : null;
      const compact =
        !["主料", "主材料", "主要食材", "主食材"].includes(group.title) &&
        !match &&
        name.length <= 3 &&
        amount.length <= 7 &&
        raw.length <= 10;
      return { name, amount: note && match ? match[1] : amount, note, compact };
    }),
  })),
);
function supplemental(step: Step) {
  const body = step.text.replace(/\s/g, "");
  return step.amounts.filter((a) => {
    const pair = (a.name + a.amount).replace(/\s/g, "");
    const escaped = pair.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
    return (
      !pair || !new RegExp(escaped + "(?=[，,、。；;：:）)！!?]|$)").test(body)
    );
  });
}
const steps = computed(() =>
  p.preview?.content.steps.map((step) => ({
    ...step,
    amounts: supplemental(step),
  })),
);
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
  const selection = window.getSelection();
  if (
    !target.closest("button") &&
    selection &&
    !selection.isCollapsed &&
    (e.currentTarget as HTMLElement).contains(selection.anchorNode)
  )
    return;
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
          <summary v-bind="attrs('ingredients')">
            <img src="./journal/basket.svg" alt="" /><mark>食材清单</mark
            ><span>{{ count }} 项</span><ChevronDown />
          </summary>
          <div v-for="(group, i) in groups" :key="i">
            <h4 v-bind="attrs('group-' + i)">{{ group.title }}</h4>
            <div class="ingredients">
              <div
                v-for="(item, j) in group.items"
                :key="j"
                v-bind="attrs('item-' + i + '-' + j)"
                :class="{ compact: item.compact }"
              >
                <template v-if="item.amount"
                  ><span>{{ item.name + " " }}</span
                  ><span
                    >{{ item.amount
                    }}<small v-if="item.note">{{ item.note }}</small></span
                  ></template
                >
                <template v-else>{{ item.name }}</template>
              </div>
            </div>
          </div>
        </details>
        <details open v-if="preview.content.preparation.length">
          <summary v-bind="attrs('preparation')">
            <img src="./journal/board.svg" alt="" /><mark>准备工作</mark
            ><span
              >{{ checked.length }}/{{
                preview.content.preparation.length
              }}</span
            ><ChevronDown />
          </summary>
          <div
            v-for="(s, i) in preview.content.preparation"
            :key="i"
            v-bind="attrs('preparation-' + i)"
            class="prep"
          >
            <input
              type="checkbox"
              v-model="checked"
              :value="i"
              :aria-label="'备菜 ' + (i + 1)"
            /><span>{{ s.title }} {{ s.text }}</span>
          </div>
        </details>
        <details open v-if="preview.content.steps.length">
          <summary v-bind="attrs('steps')">
            <img src="./journal/pan.svg" alt="" /><mark>制作步骤</mark
            ><span>{{ preview.content.steps.length }} 步</span><ChevronDown />
          </summary>
          <div
            class="step"
            v-for="(s, i) in steps"
            :key="i"
            v-bind="attrs('steps-' + i)"
          >
            <span>{{ i + 1 }}</span>
            <div>
              <strong v-if="s.title">{{ s.title }}</strong>
              <div v-if="s.amounts.length" class="amounts">
                <span v-for="(a, k) in s.amounts" :key="k"
                  >{{ a.name }} {{ a.amount }}</span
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
          <summary v-bind="attrs('tips')">
            <img src="./journal/bulb.svg" alt="" /><mark>专业贴士</mark
            ><ChevronDown />
          </summary>
          <div
            v-for="(tip, i) in preview.content.tips"
            :key="i"
            v-bind="attrs('tips-' + i)"
          >
            · {{ tip }}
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
        <details open v-if="preview.content.sources.length">
          <summary v-bind="attrs('sources')">
            <img src="./journal/link.svg" alt="" /><mark>参考资料</mark
            ><ChevronDown />
          </summary>
          <div
            v-for="(s, i) in preview.content.sources"
            :key="i"
            v-bind="attrs('sources-' + i)"
            class="source-link"
          >
            <a :href="s.url" target="_blank" rel="noopener noreferrer"
              ><Link2 />{{ s.title || s.url }}<ExternalLink /></a
            ><button v-if="editing" title="定位链接"><Pencil /></button>
          </div>
        </details>
      </article>
      <p v-else>{{ status }}</p>
    </div>
  </div>
</template>
