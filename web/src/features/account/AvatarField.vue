<script setup lang="ts">
import { ref, shallowRef, onBeforeUnmount } from "vue";
import { ImagePlus } from "@lucide/vue";
import Avatar from "./MemberAvatar.vue";
import PhotoEditor from "../editor/images/PhotoEditor.vue";
import { readPhoto, type Source, type Slot } from "../editor/images/image";
import { uploadPhoto } from "./api";
const props = defineProps<{
  id: string;
  preset?: string | null;
  csrf: string;
  blocked: boolean;
}>();
const emit = defineEmits<{
  busy: [boolean];
  error: [string];
  notice: [string];
}>();
const photo = defineModel<string | null>({ required: true }),
  source = shallowRef<Source>(),
  file = ref<HTMLInputElement>(),
  hover = ref(false);
const controller = new AbortController();
function close() {
  source.value?.bitmap.close();
  source.value = undefined;
}
function select() {
  close();
  file.value?.click();
}
function input(e: Event) {
  const el = e.target as HTMLInputElement;
  read(el.files?.[0]);
  el.value = "";
}
async function read(blob?: Blob) {
  hover.value = false;
  if (!blob || props.blocked || source.value) return;
  emit("busy", true);
  emit("error", "");
  try {
    const data = await readPhoto(blob, "cover_id");
    if (controller.signal.aborted) data.bitmap.close();
    else source.value = data;
  } catch (e) {
    emit("error", (e as Error).message);
  } finally {
    emit("busy", false);
  }
}
async function confirm(_slot: Slot, blob: Blob) {
  close();
  emit("busy", true);
  try {
    photo.value = (
      await uploadPhoto(blob, false, props.csrf, controller.signal, () => {})
    ).id;
    emit("notice", "头像已预览，保存后生效");
  } catch (e) {
    emit("error", (e as Error).message);
  } finally {
    emit("busy", false);
  }
}
function paste(e: ClipboardEvent) {
  if (
    (e.target as HTMLElement).matches("input,textarea") ||
    document.querySelector(".acct-sub[open]")
  )
    return;
  if (e.clipboardData?.files.length) {
    e.preventDefault();
    read(e.clipboardData.files[0]);
  }
}
window.addEventListener("paste", paste);
onBeforeUnmount(() => {
  controller.abort();
  close();
  window.removeEventListener("paste", paste);
});
</script>
<template>
  <div
    class="acct-picture"
    :class="{ hover }"
    @dragover.prevent="hover = true"
    @dragleave="hover = false"
    @drop.prevent="read($event.dataTransfer?.files[0])"
  >
    <Avatar :preset="preset" :id="id" :photo="photo" />
    <div>
      <input
        ref="file"
        hidden
        type="file"
        aria-label="上传头像"
        accept="image/jpeg,image/png,image/webp"
        @change="input"
      />
      <button type="button" class="bordered" @click="select">
        <ImagePlus />更换头像
      </button>
      <button
        v-if="photo"
        type="button"
        @click="
          photo = null;
          emit('notice', '保存后恢复默认头像');
        "
      >
        移除头像
      </button>
      <small>支持拖拽或粘贴 JPG、PNG、WebP</small>
    </div>
    <PhotoEditor
      v-if="source"
      :source="source"
      avatar
      @confirm="confirm"
      @close="close"
      @reselect="select"
    />
  </div>
</template>
