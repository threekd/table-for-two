<script setup lang="ts">
import { computed, onMounted, ref, watchEffect } from "vue";
import AuthShell from "./features/account/AuthShell.vue";
import AccountPanel from "./features/account/AccountPanel.vue";
const download = ref(location.hash === "#download");
const resetToken = ref(
  new URLSearchParams(location.hash.slice(1)).get("reset") ?? "",
);
const token = ref(
  new URLSearchParams(location.hash.slice(1)).get("invite") ?? "",
);
if (location.hash)
  history.replaceState(null, "", location.pathname + location.search);
import { discover, states, type Status } from "./features/account/discovery";
const status = ref<Status>("checking");
const connected = computed(
  () => status.value === "empty" || status.value === "ready",
);

const waiting = ref(false);
watchEffect(() => {
  if (!connected.value)
    document.title =
      status.value === "checking"
        ? "Table for Two"
        : `${states[status.value][0]} · Table for Two`;
});
async function check() {
  waiting.value = false;
  const timer = setTimeout(() => (waiting.value = true), 300);
  status.value = "checking";
  status.value = await discover();
  clearTimeout(timer);
}
onMounted(check);
</script>

<template>
  <AccountPanel
    v-if="connected"
    :download="download"
    @downloaded="download = false"
    :empty="status === 'empty'"
    :token="token"
    :reset-token="resetToken"
    @consumed="
      token = '';
      resetToken = '';
    "
  />
  <AuthShell v-else-if="status !== 'checking' || waiting" offline
    ><div aria-live="polite">
      <h1>{{ states[status][0] }}</h1>
      <p>{{ states[status][1] }}</p>
    </div>
    <button
      class="auth-primary"
      :disabled="status === 'checking'"
      @click="check"
    >
      {{ status === "checking" ? "连接中…" : "重试连接" }}
    </button>
  </AuthShell>
</template>
<style>
body {
  margin: 0;
  color: #422d23;
  background: #f9f5ee;
  font-family: system-ui, sans-serif;
}
h1 {
  font-size: 26px;
  margin: 12px 0;
}
p {
  font-size: 15px;
  color: #725f51;
  line-height: 1.8;
  margin: 0;
  min-height: 54px;
}
button {
  margin-top: 26px;
  border: 0;
  border-radius: 14px;
  font-size: 16px;
  letter-spacing: 1px;
  color: white;
  background: #503425;
  font-weight: 600;
  width: 100%;
  padding: 15px;
  cursor: pointer;
}
button:hover {
  background: #70432e;
}
button:disabled {
  opacity: 0.65;
}
</style>
