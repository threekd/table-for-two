<script setup lang="ts">
defineOptions({ name: "LibraryPopup" });
import { ref, onMounted, onBeforeUnmount } from "vue";
import { X } from "@lucide/vue";
const props = defineProps<{
  anchor?: HTMLElement;
  title: string;
  wide?: boolean;
  busy?: boolean;
  dirty?: boolean;
}>();
const emit = defineEmits<{ close: [] }>();
const root = ref<HTMLDialogElement>();
function close(outside = false) {
  if (
    !props.busy &&
    (!outside || !props.dirty || confirm("放弃尚未完成的修改？"))
  )
    emit("close");
}
function place() {
  const el = root.value,
    box = props.anchor?.getBoundingClientRect();
  if (!el || !box) return;
  const y =
    box.bottom + 6 + el.offsetHeight < innerHeight
      ? box.bottom + 6
      : box.top - el.offsetHeight - 6;
  el.style.left =
    Math.max(8, Math.min(innerWidth - el.offsetWidth - 10, box.left)) + "px";
  el.style.top =
    Math.max(8, Math.min(innerHeight - el.offsetHeight - 8, y)) + "px";
}
let observer: ResizeObserver;
onMounted(() => {
  root.value!.showModal();
  place();
  observer = new ResizeObserver(place);
  observer.observe(root.value!);
  window.addEventListener("resize", place);
});
onBeforeUnmount(() => {
  observer.disconnect();
  window.removeEventListener("resize", place);
  root.value?.close();
});
</script>
<template>
  <dialog
    ref="root"
    class="popup"
    :class="{ anchored: anchor, wide }"
    :aria-label="title"
    @cancel.prevent="close(true)"
    @click.self="close(true)"
  >
    <div class="pop-body">
      <div class="line" v-if="!anchor">
        <h2>{{ title }}</h2>
        <button aria-label="关闭" @click="close(true)"><X /></button>
      </div>
      <slot />
    </div>
  </dialog>
</template>
