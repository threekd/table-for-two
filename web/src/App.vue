<script setup lang="ts">
import { computed, onMounted, ref } from "vue";
import Bowls from "./BrandBowls.vue";
import AccountPanel from "./features/account/AccountPanel.vue";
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
const host = location.host;
async function check() {
  status.value = "checking";
  status.value = await discover();
}
onMounted(check);
</script>

<template>
  <main>
    <section>
      <Bowls />
      <div class="brand">Table for Two</div>
      <div class="server"><i :class="{ connected }"></i>{{ host }}</div>
      <AccountPanel
        v-if="connected"
        :empty="status === 'empty'"
        :token="token"
        :reset-token="resetToken"
        @consumed="
          token = '';
          resetToken = '';
        "
      />
      <div v-else aria-live="polite">
        <h1>{{ states[status][0] }}</h1>
        <p>{{ states[status][1] }}</p>
      </div>
      <button
        v-if="!connected"
        :disabled="status === 'checking'"
        @click="check"
      >
        {{
          status === "checking"
            ? "连接中…"
            : connected
              ? "重新检查"
              : "重试连接"
        }}
      </button>
    </section>
  </main>
</template>
<style>
body {
  margin: 0;
  color: #422d23;
  background: #f9f5ee;
  font-family: system-ui, sans-serif;
}
main {
  min-height: 100svh;
  display: grid;
  place-items: center;
  background: radial-gradient(ellipse at top, #fff9ed, transparent 75%);
}
section {
  text-align: center;
  box-sizing: border-box;
  width: min(440px, 92vw);
  background: #fffdfa;
  border: 1px solid #ebdecd;
  border-radius: 28px;
  box-shadow: 0 18px 60px #99744615;
  padding: 24px clamp(20px, 5vw, 40px);
  margin: 20px 0;
  overflow-wrap: anywhere;
}
svg {
  width: 124px;
}
.brand {
  font:
    italic bold 26px Georgia,
    serif;
  margin: 4px 0 18px;
}
.server {
  border-top: 1px dashed #d6c6bc;
  padding-top: 14px;
  font-size: 14px;
  color: #756557;
  overflow-wrap: anywhere;
}
i {
  display: inline-block;
  width: 8px;
  height: 8px;
  border-radius: 50%;
  background: #da8d57;
  margin-right: 8px;
}
.connected {
  background: #659570;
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
@media (max-height: 820px) {
  section {
    padding-block: 16px;
    margin-block: 8px;
  }
  svg {
    width: 90px;
  }
  .brand {
    font-size: 21px;
    margin: 0 0 10px;
  }
  .server {
    padding-top: 8px;
  }
  h1 {
    margin: 6px 0;
    font-size: 23px;
  }
  button {
    margin-top: 16px;
  }
}
</style>
