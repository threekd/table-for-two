<script setup lang="ts">
import { ref, computed, onMounted, onBeforeUnmount } from "vue";
import {
  ArrowLeft,
  Save,
  Check,
  Ellipsis,
  SlidersHorizontal,
  ChevronDown,
  ImagePlus,
  Plus,
  Archive,
  Copy,
  Download,
  BookOpen,
  Settings2,
} from "@lucide/vue";
import Popup from "../library/Popup.vue";
import Picker from "../library/Picker.vue";
import { tint } from "../library/catalog";
import type { Options, Taxon } from "./types";
import { picture, type Settings } from "./settings";
const p = defineProps<{
  text: string;
  name: string;
  existing: boolean;
  csrf: string;
  options: Options;
  fields: Settings;
  dirty: boolean;
  saving: boolean;
  conflict: boolean;
  local: string;
  failed: boolean;
  numbers: boolean;
  sync: boolean;
}>();
const emit = defineEmits<{
  back: [];
  save: [];
  jump: [];
  settings: [];
  archive: [];
  change: [Settings];
  created: [keyof Options, Taxon];
  numbers: [];
  sync: [];
}>();
const panel = ref(""),
  anchor = ref<HTMLElement>(),
  choice = ref<string[]>([]),
  busy = ref(false),
  copied = ref("");
const photo = computed(() => p.fields.cutout_id || p.fields.cover_id);
const category = computed(() =>
  p.options.categories.find((t) => t.id === p.fields.category_id),
);
const selected = computed(() =>
  p.options.tags.filter((t) => p.fields.tag_ids.includes(t.id)),
);
const online = ref(navigator.onLine);
function network() {
  online.value = navigator.onLine;
}
onMounted(() => {
  window.addEventListener("online", network);
  window.addEventListener("offline", network);
});
onBeforeUnmount(() => {
  window.removeEventListener("online", network);
  window.removeEventListener("offline", network);
});
function open(name: string, e?: Event) {
  panel.value = name;
  copied.value = "";
  anchor.value = e?.currentTarget as HTMLElement | undefined;
  choice.value =
    name === "所属分类"
      ? p.fields.category_id
        ? [p.fields.category_id]
        : []
      : [...p.fields.tag_ids];
}
function patch(change: Partial<Settings>) {
  emit("change", { ...p.fields, ...change });
  panel.value = "";
}
async function copy() {
  try {
    await navigator.clipboard.writeText(p.text);
    copied.value = "正文已复制";
  } catch {
    copied.value = "复制失败，请在正文中全选并复制";
  }
}
function download() {
  const a = document.createElement("a");
  a.href = URL.createObjectURL(
    new Blob([p.text], { type: "text/markdown;charset=utf-8" }),
  );
  a.download = (p.name || "菜谱").replace(/[\\/:*?"<>|]/g, "_") + ".md";
  a.click();
  setTimeout(() => URL.revokeObjectURL(a.href), 10000);
  panel.value = "";
}
</script>
<template>
  <header class="edit-head">
    <button title="返回菜谱库" :disabled="saving" @click="emit('back')">
      <ArrowLeft /><span>菜谱库</span>
    </button>
    <span class="slash">/</span>
    <h1>
      <button title="定位菜名" @click="emit('jump')">
        {{ name || "新建菜谱" }}
      </button>
    </h1>
    <span class="state" role="status">
      <template v-if="saving">保存中…</template>
      <template v-else-if="conflict">检测到其他修改</template>
      <template v-else-if="failed">保存失败</template>
      <template v-else-if="dirty"
        ><Check v-if="local === '本机已暂存'" />{{ online ? "" : "离线 · "
        }}{{ local || "未保存" }}</template
      >
      <template v-else><Check />已保存</template></span
    >
    <button class="bordered" title="更多操作" @click="open('更多操作', $event)">
      <Ellipsis />
    </button>
    <button
      class="accent"
      aria-label="保存"
      title="保存 Ctrl+S"
      @click="emit('save')"
      :disabled="saving || !dirty || conflict"
    >
      <Save /><span>{{ failed ? "重试" : "保存" }}</span>
    </button>
  </header>
  <div class="metadata">
    <button title="设置菜品图片" class="miniature" @click="emit('settings')">
      <img
        v-if="photo"
        :class="{ cutout: fields.cutout_id }"
        :src="picture(photo)"
        alt="菜品缩略图"
      /><ImagePlus v-else />
    </button>
    <button
      class="meta-category"
      title="修改分类"
      @click="open('所属分类', $event)"
    >
      <span>{{ category?.name || "未分类" }}</span><ChevronDown />
    </button>
    <div class="meta-tags">
      <button
        v-for="t in selected"
        :key="t.id"
        :style="tint(t)"
        class="pill"
        :title="t.name"
        @click="open('编辑标签', $event)"
      >
        {{ t.name }}
      </button>
      <button
        class="add-tag"
        title="编辑标签"
        @click="open('编辑标签', $event)"
      >
        <Plus />标签
      </button>
    </div>
    <button
      class="listing"
      :class="{ live: fields.is_listed }"
      title="上架状态随菜谱保存"
      @click="open('上架状态', $event)"
    >
      {{ fields.is_listed ? "已上架" : "已下架" }}<ChevronDown />
    </button>
    <button
      class="bordered"
      aria-label="菜品设置"
      title="菜品设置"
      @click="emit('settings')"
    >
      <SlidersHorizontal /><span>菜品设置</span>
    </button>
  </div>
  <Popup
    v-if="panel"
    :title="panel"
    :key="panel"
    :anchor="anchor"
    :dirty="panel === '编辑标签' && choice.join() !== fields.tag_ids.join()"
    :busy="busy"
    @close="panel = ''"
  >
    <template v-if="panel === '更多操作'">
      <button
        v-if="existing"
        @click="
          panel = '';
          emit('archive');
        "
      >
        <Archive />导入记录
      </button>
      <button @click="download"><Download />导出 Markdown</button>
      <button @click="copy"><Copy />复制 Markdown 正文</button>
      <small v-if="copied">{{ copied }}</small>
      <button @click="open('编写规范')"><BookOpen />编写规范</button>
      <button @click="open('编辑器偏好')"><Settings2 />编辑器偏好</button>
    </template>
    <template v-else-if="panel === '编写规范'">
      <p>
        用一个一级标题填写菜名，二级标题划分章节，三级标题划分食材组。食材与用量之间留空格。步骤里只标注本次用量。
      </p>
      <pre>
# 洋葱炒鸡蛋

## 食材
### 主料
- 鸡蛋 3 个

## 备菜
- 鸡蛋打散。

## 做法
1. **炒鸡蛋** 加入食用油 15ml，倒入蛋液。

## 小贴士
- 鸡蛋凝固后及时盛出。

## 参考资料
- [视频](https://example.com)</pre>
    </template>
    <template v-else-if="panel === '编辑器偏好'">
      <label
        ><input type="checkbox" :checked="numbers" @change="emit('numbers')" />
        显示行号</label
      >
      <label
        ><input type="checkbox" :checked="sync" @change="emit('sync')" />
        同步滚动</label
      >
      <small>拖动中间分隔线调整宽度，双击恢复默认比例。</small>
    </template>
    <template v-else-if="panel === '上架状态'">
      <button @click="patch({ is_listed: true })">
        上架<Check v-if="fields.is_listed" /></button
      ><button @click="patch({ is_listed: false })">
        下架<Check v-if="!fields.is_listed" /></button
      ><small>保存菜谱后生效</small>
    </template>
    <Picker
      v-else-if="panel === '所属分类'"
      category
      :items="options.categories"
      :csrf="csrf"
      v-model="choice"
      @created="emit('created', 'categories', $event)"
      @busy="busy = $event"
      @choose="patch({ category_id: choice[0] ?? null })"
    />
    <template v-else>
      <Picker
        :items="options.tags"
        :csrf="csrf"
        v-model="choice"
        @created="emit('created', 'tags', $event)"
        @busy="busy = $event"
      />
      <div class="actions">
        <button :disabled="busy" @click="panel = ''">取消</button
        ><button
          class="accent"
          :disabled="busy"
          @click="patch({ tag_ids: choice })"
        >
          完成
        </button>
      </div>
    </template>
    <small v-if="panel === '编辑标签' || panel === '所属分类'"
      >新增项立即共享，关联随菜谱保存。</small
    >
  </Popup>
</template>
