<script setup lang="ts">
import { ref } from "vue";
import { Eye, EyeOff } from "@lucide/vue";
const value = defineModel<string>({ required: true });
defineProps<{
  id: string;
  label: string;
  hint: string;
  autocomplete: string;
}>();
const shown = ref(false);
</script>
<template>
  <div>
    <label :for="id">{{ label }}</label>
    <div class="auth-secret">
      <input
        :id="id"
        v-model="value"
        :type="shown ? 'text' : 'password'"
        :autocomplete="autocomplete"
        :placeholder="hint"
        required
        :maxlength="id === 'code' ? undefined : 128"
        :minlength="autocomplete === 'new-password' ? 12 : 1"
      />
      <button
        type="button"
        :aria-label="(shown ? '隐藏' : '显示') + label"
        :aria-pressed="shown"
        @click="shown = !shown"
      >
        <EyeOff v-if="shown" /><Eye v-else />
      </button>
    </div>
  </div>
</template>
