<script setup lang="ts">
import {
  computed,
  ref,
  shallowRef,
  onMounted,
  onBeforeUnmount,
  watch,
} from "vue";
import {
  Plus,
  Ellipsis,
  ZoomIn,
  Crop,
  RefreshCw,
  Download,
  Trash2,
} from "@lucide/vue";
import { request, uploadPhoto } from "../../account/api";
import { picture, type Settings } from "../settings";
import type { Media } from "../types";
import {
  readPhoto,
  sizeText,
  slots,
  type Source,
  type Slot,
  type SavedPhotos,
} from "./image";
import PhotoEditor from "./PhotoEditor.vue";
import Popup from "../../library/Popup.vue";
const p = defineProps<{ fields: Settings; csrf: string; blocked: boolean }>();
const emit = defineEmits<{
  change: [Slot, string | null];
  busy: [boolean];
  dirty: [boolean];
}>();
const photos = defineModel<SavedPhotos>({ required: true });
const meta = ref<Record<string, Media>>({}),
  error = ref(""),
  active = ref<Slot>("cover_id"),
  menu = ref(""),
  target = ref<HTMLElement>();
const root = ref<HTMLElement>(),
  source = shallowRef<Source>(),
  reading = ref(false),
  over = ref<Slot>();
const undone = ref<Partial<Record<Slot, string>>>({}),
  pending = shallowRef<Blob>(),
  progress = ref(0),
  sending = ref(false);
const pasted = shallowRef<File>();
let controller: AbortController | undefined,
  alive = true;
const id = computed(() => p.fields[active.value]);
const uploading = computed(
  () => reading.value || sending.value || !!source.value,
);
watch(uploading, (v) => emit("busy", v), { flush: "sync" });
watch(pending, (v) => emit("dirty", !!v));
watch(
  () => [p.fields.cover_id, p.fields.cutout_id],
  (ids) => {
    for (const value of ids)
      if (value && !meta.value[value])
        request<Media>("media/" + value)
          .then((m) => (meta.value[m.id] = m))
          .catch(() => {
            if (
              alive &&
              [p.fields.cover_id, p.fields.cutout_id].includes(value)
            )
              error.value = "图片不可用，请重新上传";
          });
  },
  { immediate: true },
);
function choose(key: Slot) {
  active.value = key;
  menu.value = "";
  root.value
    ?.querySelector<HTMLInputElement>('input[data-slot="' + key + '"]')
    ?.click();
}
function dismiss() {
  source.value?.bitmap.close();
  source.value = undefined;
}
async function read(key: Slot, blob?: Blob) {
  if (!blob || uploading.value || p.blocked || pending.value) return;
  menu.value = "";
  error.value = "";
  reading.value = true;
  active.value = key;
  try {
    const data = await readPhoto(blob, key);
    if (alive) source.value = data;
    else data.bitmap.close();
  } catch (e) {
    error.value = (e as Error).message;
  } finally {
    reading.value = false;
  }
}
function input(key: Slot, e: Event) {
  const el = e.target as HTMLInputElement;
  read(key, el.files?.[0]);
  el.value = "";
}
function paste(e: ClipboardEvent) {
  if (
    p.blocked ||
    pending.value ||
    menu.value ||
    uploading.value ||
    !root.value?.closest("dialog")?.matches(":modal") ||
    document.querySelector(".drawer dialog[open]")
  )
    return;
  const t = e.target as HTMLElement;
  if (t.matches("input,textarea,select") || t.isContentEditable) return;
  const file = e.clipboardData?.files[0];
  if (!file) return;
  e.preventDefault();
  const key = t.closest<HTMLElement>("[data-key]")?.dataset.key as
    Slot | undefined;
  if (key) read(key, file);
  else {
    pasted.value = file;
    target.value = undefined;
    menu.value = "粘贴图片";
  }
}
function drop(key: Slot, e: DragEvent) {
  over.value = undefined;
  if (e.dataTransfer?.files.length !== 1) {
    error.value = "请每次拖入一张图片";
    return;
  }
  read(key, e.dataTransfer.files[0]);
}
async function crop() {
  if (!id.value) return;
  const key = active.value,
    src = picture(id.value, true);
  menu.value = "";
  reading.value = true;
  try {
    const r = await fetch(src, { redirect: "error", cache: "no-store" });
    if (!r.ok) throw Error("无法加载原图，请重新选择");
    const blob = await r.blob();
    reading.value = false;
    if (alive) await read(key, blob);
  } catch (e) {
    error.value = (e as Error).message;
    reading.value = false;
  }
}
async function send(key: Slot, blob: Blob) {
  if (sending.value) return;
  sending.value = true;
  active.value = key;
  pending.value = blob;
  dismiss();
  progress.value = 0;
  error.value = "";
  controller = new AbortController();
  try {
    const data = await uploadPhoto(
      blob,
      key === "cutout_id",
      p.csrf,
      controller.signal,
      (v) => (progress.value = v),
    );
    if (!alive || controller.signal.aborted) return;
    meta.value[data.id] = data;
    photos.value = { ...photos.value, [key]: { id: data.id, blob } };
    emit("change", key, data.id);
    delete undone.value[key];
    pending.value = undefined;
  } catch (e) {
    if (!controller.signal.aborted) error.value = (e as Error).message;
  } finally {
    sending.value = false;
  }
}
function cancelUpload() {
  controller?.abort();
  pending.value = undefined;
  error.value = "";
}
function remove() {
  if (id.value) {
    undone.value[active.value] = id.value;
    emit("change", active.value, null);
  }
  menu.value = "";
}
function info(key: Slot) {
  return meta.value[p.fields[key] ?? ""];
}
onMounted(() => window.addEventListener("paste", paste));
onBeforeUnmount(() => {
  alive = false;
  controller?.abort();
  dismiss();
  window.removeEventListener("paste", paste);
});
</script>
<template>
  <div ref="root" class="photos-grid">
    <div
      v-for="(label, key) in slots"
      :key="key"
      class="photo-slot"
      :data-key="key"
    >
      <input
        type="file"
        hidden
        :data-slot="key"
        :aria-label="'上传' + label"
        accept="image/jpeg,image/png,image/webp"
        @change="input(key, $event)"
      />
      <div
        class="photo-well"
        :class="{ over: over === key, empty: !fields[key] }"
        :data-bg="key === 'cutout_id' ? '棋盘格' : '浅色'"
        @dragover.prevent="over = key"
        @dragleave="over = undefined"
        @drop.prevent="drop(key, $event)"
      >
        <button
          class="photo-main"
          :disabled="uploading || !!pending"
          :title="fields[key] ? '查看' + label : '选择' + label"
          @click="
            fields[key]
              ? ((active = key), (target = undefined), (menu = '查看大图'))
              : choose(key)
          "
        >
          <img
            v-if="fields[key]"
            :class="{ isolated: key === 'cutout_id' }"
            :src="picture(fields[key]!)"
            :alt="label"
          />
          <template v-else
            ><Plus />上传{{ label }}<small>点击或拖拽图片</small></template
          >
        </button>
        <div v-if="fields[key] && !uploading && !pending" class="hover-tools">
          <button
            title="放大"
            @click="
              active = key;
              target = undefined;
              menu = '查看大图';
            "
          >
            <ZoomIn />
          </button>
          <button
            title="裁剪"
            @click="
              active = key;
              crop();
            "
          >
            <Crop />
          </button>
          <button title="更换" @click="choose(key)"><RefreshCw /></button>
        </div>
        <div class="drop-tip" v-if="over === key">松开上传为{{ label }}</div>
      </div>
      <div class="line">
        <strong>{{ label }}</strong>
        <button
          v-if="fields[key]"
          :disabled="uploading || !!pending"
          :aria-label="label + '操作'"
          @click="
            active = key;
            target = $event.currentTarget as HTMLElement;
            menu = '图片操作';
          "
        >
          <Ellipsis />
        </button>
        <button
          v-else-if="undone[key]"
          :disabled="uploading || !!pending"
          @click="
            emit('change', key, undone[key]!);
            delete undone[key];
          "
        >
          撤销移除
        </button>
      </div>
      <small v-if="info(key)"
        >{{ info(key).width }} × {{ info(key).height }} ·
        {{ sizeText(info(key).byte_size) }}</small
      >
      <small v-else-if="!fields[key]">{{
        key === "cover_id" ? "适合实拍照片" : "透明 PNG 或 WebP"
      }}</small>
    </div>
  </div>
  <div v-if="sending" class="line transfer">
    <progress :value="progress" max="100" />{{
      progress === 100 ? "处理中…" : progress + "%"
    }}<button @click="cancelUpload">取消上传</button>
  </div>
  <div v-else-if="pending" class="line">
    <button @click="send(active, pending)">重试上传</button
    ><button @click="cancelUpload">放弃上传</button>
  </div>
  <small v-else-if="reading">读取图片中…</small>
  <small v-else-if="!fields.cover_id || !fields.cutout_id"
    >支持粘贴、拖拽或选择 JPG、PNG、WebP，单张 ≤ 15 MiB</small
  >
  <p role="alert" v-if="error">{{ error }}</p>
  <PhotoEditor
    v-if="source"
    :source="source"
    @close="dismiss"
    @reselect="
      dismiss();
      choose(active);
    "
    @confirm="send"
  />
  <Popup
    v-if="menu"
    :key="menu"
    :title="menu"
    :anchor="target"
    :wide="menu === '查看大图'"
    @close="
      menu = '';
      pasted = undefined;
    "
  >
    <template v-if="menu === '粘贴图片'"
      ><button
        v-for="(label, key) in slots"
        :key="key"
        @click="
          read(key, pasted);
          pasted = undefined;
        "
      >
        用作{{ label }}
      </button></template
    >
    <template v-else-if="menu === '图片操作' && id">
      <button
        @click="
          target = undefined;
          menu = '查看大图';
        "
      >
        <ZoomIn />查看大图
      </button>
      <button @click="choose(active)"><RefreshCw />更换图片</button>
      <button @click="crop"><Crop />裁剪与旋转</button>
      <a
        class="download-photo"
        :href="picture(id, true)"
        :download="slots[active]"
        ><Download />下载图片</a
      >
      <button class="danger" @click="remove">
        <Trash2 />移除{{ slots[active] }}
      </button>
    </template>
    <img
      v-else-if="id"
      class="lightbox"
      :data-bg="active === 'cutout_id' ? '棋盘格' : '浅色'"
      :src="picture(id, true)"
      :alt="slots[active]"
    />
  </Popup>
</template>
