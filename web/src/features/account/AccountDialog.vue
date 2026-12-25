<script setup lang="ts">
import { onMounted, ref } from "vue";
import { X } from "@lucide/vue";
defineProps<{ title: string; busy?: boolean }>();
defineEmits<{ close: [] }>();
const modal = ref<HTMLDialogElement>();
onMounted(() => modal.value!.showModal());
</script>
<template>
  <dialog
    ref="modal"
    class="acct-sub"
    :aria-label="title"
    @cancel.prevent="!busy && $emit('close')"
  >
    <div class="acct-head">
      <h2>{{ title }}</h2>
      <button aria-label="关闭弹窗" :disabled="busy" @click="$emit('close')">
        <X />
      </button>
    </div>
    <div class="acct-subbody"><slot /></div>
    <div class="acct-actions" :inert="busy"><slot name="actions" /></div>
  </dialog>
</template>
