<script setup lang="ts">
import { ref, onMounted } from "vue";
import { ImagePlus, X, Upload, Check } from "@lucide/vue";
import type { Options, Media } from "./types";
import { picture, type Settings } from "./settings";
import { request } from "../account/api";
const props = defineProps<{
  options: Options;
  csrf: string;
  name: string;
  initial: Settings;
}>();
const emit = defineEmits<{ cancel: []; apply: [Settings] }>();
const fields = ref({ ...props.initial, tag_ids: [...props.initial.tag_ids] });
const root = ref<HTMLDialogElement>(),
  busy = ref(""),
  error = ref("");
const pictures = [
  { key: "cover_id", label: "菜品封面" },
  { key: "cutout_id", label: "透明图" },
] as const;
async function upload(e: Event, key: (typeof pictures)[number]["key"]) {
  const input = e.target as HTMLInputElement,
    file = input.files?.[0];
  if (!file || busy.value) return;
  input.value = "";
  busy.value = key;
  error.value = "";
  try {
    if (file.size > 15 * 1024 * 1024) throw Error("图片不能超过 15 MiB");
    const body = new FormData();
    body.append("file", file);
    const data = await request<Media>(
      "media" + (key === "cutout_id" ? "?transparent=true" : ""),
      "POST",
      body,
      props.csrf,
    );
    fields.value[key] = data.id;
  } catch (e) {
    error.value = (e as Error).message;
  } finally {
    busy.value = "";
  }
}
function apply() {
  if (busy.value) return;
  const missingCategory =
    fields.value.category_id &&
    !props.options.categories.some((t) => t.id === fields.value.category_id);
  const missingTags = fields.value.tag_ids.some(
    (id) => !props.options.tags.some((t) => t.id === id),
  );
  if (
    (missingCategory || missingTags) &&
    !confirm("原分类或标签已不可用，确认移除失效的关联吗？")
  )
    return;
  if (
    fields.value.category_id &&
    !props.options.categories.some((t) => t.id === fields.value.category_id)
  )
    fields.value.category_id = null;
  fields.value.tag_ids = fields.value.tag_ids.filter((id) =>
    props.options.tags.some((t) => t.id === id),
  );
  emit("apply", fields.value);
}
onMounted(() => root.value?.showModal());
</script>
<template>
  <dialog
    class="drawer"
    ref="root"
    @cancel.prevent="emit('cancel')"
    aria-label="菜品设置"
  >
    <header>
      <h1>菜品设置</h1>
      <button aria-label="关闭设置" @click="emit('cancel')"><X /></button>
    </header>
    <div class="drawer-body">
      <div class="field photos">
        <b>菜品图片</b>
        <div class="photo-pair">
          <div v-for="p in pictures" :key="p.key">
            <div class="tile" :class="{ alpha: p.key === 'cutout_id' }">
              <a
                v-if="fields[p.key]"
                :href="picture(fields[p.key]!, true)"
                target="_blank"
                rel="noopener"
                ><img :src="picture(fields[p.key]!)" :alt="p.label"
              /></a>
              <ImagePlus v-else />
              <button
                v-if="fields[p.key]"
                :title="'移除' + p.label"
                @click="fields[p.key] = null"
              >
                <X />
              </button>
            </div>
            <label class="upload"
              ><Upload />{{ busy === p.key ? "上传中…" : p.label
              }}<input
                type="file"
                :aria-label="'上传' + p.label"
                accept="image/png,image/jpeg,image/webp"
                :disabled="!!busy"
                @change="upload($event, p.key)"
            /></label>
          </div>
        </div>
      </div>
      <p role="alert" v-if="error">{{ error }}</p>
      <label class="field"
        ><b>菜品名称</b
        ><input readonly :value="name" placeholder="取自正文一级标题"
      /></label>
      <label class="field"
        ><b>所属分类</b
        ><select v-model="fields.category_id" aria-label="所属分类">
          <option :value="null">未分类</option>
          <option v-for="t in options.categories" :key="t.id" :value="t.id">
            {{ t.name }}
          </option>
        </select></label
      >
      <div class="field">
        <b>标签</b>
        <div class="tag-pick">
          <span v-if="!options.tags.length">可在「分类与标签」页新建</span>
          <label
            v-for="t in options.tags"
            :key="t.id"
            class="pill"
            :class="{ picked: fields.tag_ids.includes(t.id) }"
          >
            <input
              type="checkbox"
              v-model="fields.tag_ids"
              :value="t.id"
            /><Check v-if="fields.tag_ids.includes(t.id)" />{{ t.name }}</label
          >
        </div>
      </div>
      <label class="field"
        ><b>口味</b
        ><input
          v-model="fields.flavor"
          list="flavors"
          maxlength="100"
          placeholder="如家常、酸甜"
        /><datalist id="flavors">
          <option
            v-for="t in ['家常', '清淡', '酸甜', '香辣', '咸鲜']"
            :key="t"
          >
            {{ t }}
          </option>
        </datalist></label
      >
      <label class="field"
        ><b>菜品简介</b
        ><textarea
          v-model="fields.summary"
          maxlength="2000"
          rows="3"
          placeholder="这道菜有什么特点？"
        />
      </label>
      <label class="line toggle"
        ><strong>上架到菜单</strong
        ><input type="checkbox" role="switch" v-model="fields.is_listed"
      /></label>
      <p>点击完成后，保存菜谱才会生效。</p>
    </div>
    <footer class="line">
      <button class="bordered" @click="emit('cancel')">取消</button
      ><button class="accent" @click="apply" :disabled="!!busy">完成</button>
    </footer>
  </dialog>
</template>
