<script setup lang="ts">
import Picker from "../library/Picker.vue";
import Popup from "../library/Popup.vue";
import { tint } from "../library/catalog";
import { computed, ref, onMounted, shallowRef } from "vue";
import { X, Eye, Pencil, Plus, ChevronDown } from "@lucide/vue";
import type { Options, Taxon } from "./types";
import type { Settings } from "./settings";
import PhotoSlots from "./images/PhotoSlots.vue";
import DishShowcase from "./images/DishShowcase.vue";
import type { SavedPhotos } from "./images/image";
import "./images/photos.css";
const p = defineProps<{
  options: Options;
  csrf: string;
  name: string;
  initial: Settings;
  ingredients: string[];
  hasSteps: boolean;
  quick?: boolean;
  simple?: boolean;
  saving?: boolean;
  failure?: string;
}>();
const emit = defineEmits<{
  created: [keyof Options, Taxon];
  cancel: [];
  apply: [Settings, SavedPhotos, string];
  rename: [];
}>();
const simpleName = ref(p.name);
const fields = ref({ ...p.initial, tag_ids: [...p.initial.tag_ids] });
const photos = shallowRef<SavedPhotos>({});
const root = ref<HTMLDialogElement>(),
  busy = ref(false),
  creating = ref(false),
  pending = ref(false),
  panel = ref(""),
  anchor = ref<HTMLElement>(),
  choice = ref<string[]>([]);
const category = computed(
  () =>
    p.options.categories.find((t) => t.id === fields.value.category_id)?.name ??
    "未分类",
);
const tags = computed(() =>
  p.options.tags.filter((t) => fields.value.tag_ids.includes(t.id)),
);
const dirty = computed(
  () =>
    (p.simple && simpleName.value !== p.name) ||
    JSON.stringify(fields.value) !== JSON.stringify(p.initial) ||
    pending.value,
);
function open(name: string, e?: Event) {
  anchor.value = e?.currentTarget as HTMLElement | undefined;
  choice.value =
    name === "所属分类"
      ? fields.value.category_id
        ? [fields.value.category_id]
        : []
      : [...fields.value.tag_ids];
  panel.value = name;
}
function close(rename = false) {
  if (p.saving || creating.value) return;
  if (busy.value || dirty.value) {
    open(rename ? "返回编辑菜名？" : "放弃本次修改？");
    return;
  }
  if (rename) emit("rename");
  else emit("cancel");
}
function apply() {
  if (busy.value || creating.value || p.saving || pending.value) return;
  const ids = tags.value.map((t) => t.id);
  const missing =
    fields.value.category_id &&
    !p.options.categories.some((t) => t.id === fields.value.category_id);
  if (
    (missing || ids.length !== fields.value.tag_ids.length) &&
    !confirm("原分类或标签已不可用，确认移除失效的关联吗？")
  )
    return;
  emit(
    "apply",
    {
      ...fields.value,
      category_id: missing ? null : fields.value.category_id,
      tag_ids: fields.value.tag_ids.filter((id) => ids.includes(id)),
    },
    photos.value,
    simpleName.value.trim(),
  );
}
onMounted(() => root.value!.showModal());
</script>
<template>
  <dialog
    class="drawer dish-settings"
    ref="root"
    @cancel.prevent="close()"
    @click.self="$event.clientX < root!.getBoundingClientRect().left && close()"
    aria-label="菜品设置"
    @dragover.prevent
    @drop.prevent
  >
    <div class="modal-heading">
      <div>
        <strong v-if="simple">{{
          name ? "编辑简单菜品" : "添加简单菜品"
        }}</strong>
        <strong v-else>菜品设置</strong
        ><button v-if="!simple" title="编辑菜名" @click="close(true)">
          {{ name || "未命名菜品" }}<Pencil />
        </button>
      </div>
      <button aria-label="关闭设置" @click="close()"><X /></button>
    </div>
    <div class="drawer-body" :inert="saving">
      <label v-if="simple" class="simple-name"
        >菜名
        <input
          v-model="simpleName"
          placeholder="例如米饭、馒头"
          maxlength="100"
          autofocus
        />
      </label>
      <div class="line">
        <h2>菜品图片</h2>
        <button @click="open('预览')"><Eye />查看预览</button>
      </div>
      <PhotoSlots
        v-model="photos"
        :fields="fields"
        :csrf="csrf"
        :blocked="!!saving || !!panel || pending"
        @busy="busy = $event"
        @dirty="pending = $event"
        @change="(key, id) => (fields[key] = id)"
      />
      <div class="settings-main">
        <h2>基本信息</h2>
        <b>所属分类</b>
        <button
          class="bordered category-pick"
          aria-label="所属分类"
          @click="open('所属分类', $event)"
        >
          {{ category }}<ChevronDown />
        </button>
        <b>菜品标签</b>
        <div class="chosen">
          <button
            class="pill"
            v-for="t in tags"
            :key="t.id"
            :style="tint(t)"
            :title="'移除标签 ' + t.name"
            @click="fields.tag_ids = fields.tag_ids.filter((id) => id !== t.id)"
          >
            {{ t.name }}<X />
          </button>
          <button class="add-tag" @click="open('菜品标签', $event)">
            <Plus />标签
          </button>
        </div>
        <label
          ><b>菜品简介</b
          ><textarea
            v-model="fields.summary"
            maxlength="2000"
            rows="3"
            placeholder="介绍一下这道菜，或者写点你想说的话……"
          />
        </label>
        <div class="line">
          <small>建议 50 字以内</small
          ><small>{{ fields.summary?.length ?? 0 }}/2000</small>
        </div>
      </div>
      <label class="line toggle"
        ><strong>上架到菜单<small>上架后可以在手机菜单中点选</small></strong
        ><input type="checkbox" role="switch" v-model="fields.is_listed"
      /></label>
      <small v-if="fields.is_listed && !hasSteps && !simple"
        >当前尚未填写做法，仍可正常点单。</small
      >
    </div>
    <p v-if="failure" role="alert">{{ failure }}</p>
    <footer class="line">
      <small v-if="!quick">随菜谱一起保存</small>
      <button class="bordered" :disabled="saving || creating" @click="close()">
        取消
      </button>
      <button
        class="accent"
        @click="apply"
        :disabled="
          busy ||
          pending ||
          saving ||
          creating ||
          (simple && !simpleName.trim())
        "
      >
        {{ simple && !name ? "保存菜品" : quick ? "保存修改" : "完成" }}
      </button>
    </footer>
    <DishShowcase
      v-if="panel === '预览'"
      :fields="fields"
      :name="simple ? simpleName : name"
      :category="category"
      :tags="tags"
      :ingredients="ingredients"
      @close="panel = ''"
    />
    <Popup
      v-else-if="panel"
      :key="panel"
      :title="panel"
      :anchor="anchor"
      :busy="creating"
      :dirty="panel === '菜品标签' && choice.join() !== fields.tag_ids.join()"
      @close="panel = ''"
    >
      <template v-if="anchor">
        <Picker
          v-if="panel === '所属分类'"
          category
          :items="options.categories"
          :csrf="csrf"
          v-model="choice"
          @busy="creating = $event"
          @created="emit('created', 'categories', $event)"
          @choose="
            fields.category_id = choice[0] ?? null;
            panel = '';
          "
        />
        <template v-else>
          <Picker
            :items="options.tags"
            :csrf="csrf"
            v-model="choice"
            @busy="creating = $event"
            @created="emit('created', 'tags', $event)"
            inline
          />
          <div class="actions">
            <button :disabled="creating" @click="panel = ''">取消</button
            ><button
              :disabled="creating"
              class="accent"
              @click="
                fields.tag_ids = choice;
                panel = '';
              "
            >
              完成
            </button>
          </div></template
        >
        <small>新增项立即共享，关联随菜品保存。</small>
      </template>
      <template v-else
        ><p>关闭将放弃抽屉中未确认的修改{{ busy ? "并中止当前上传" : "" }}。</p>
        <div class="actions">
          <button
            class="danger"
            @click="
              panel === '返回编辑菜名？' ? emit('rename') : emit('cancel')
            "
          >
            放弃修改
          </button>
          <button class="accent" @click="panel = ''">继续编辑</button>
        </div></template
      >
    </Popup>
  </dialog>
</template>

<style scoped>
.simple-name {
  display: grid;
  gap: 8px;
  margin-bottom: 18px;
  font-weight: 600;
}
.simple-name input {
  font: inherit;
  color: inherit;
  background: transparent;
  border: 1px solid #cbbfb2;
  border-radius: 9px;
  padding: 10px;
}
</style>
