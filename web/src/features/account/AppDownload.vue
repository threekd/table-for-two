<script setup lang="ts">
import { onMounted, ref } from "vue";
import QRCode from "qrcode";
import { Download, X, Smartphone } from "@lucide/vue";
import { request } from "./api";
type Release = {
  version_name: string;
  version_code: number;
  published_at: string;
  file_size: number;
  release_notes: string[];
  sha256: string;
};
const emit = defineEmits<{ close: [] }>();
const root = ref<HTMLDialogElement>(),
  items = ref<Release[]>([]),
  qr = ref(""),
  error = ref(""),
  loading = ref(true);
async function load() {
  loading.value = true;
  error.value = "";
  try {
    const data = await request<{ items: Release[] }>(
      "app-updates/android/releases",
    );
    items.value = data.items;
    qr.value = await QRCode.toDataURL(location.origin + "/#download", {
      width: 240,
      margin: 2,
      color: { dark: "#402514" },
    });
  } catch (e) {
    error.value = e instanceof Error ? e.message : "无法读取版本";
  } finally {
    loading.value = false;
  }
}
onMounted(() => {
  root.value!.showModal();
  load();
});
</script>
<template>
  <dialog
    ref="root"
    class="app-download"
    aria-label="下载 App"
    @cancel.prevent="emit('close')"
  >
    <div class="acct-head">
      <h2>下载 App</h2>
      <button aria-label="关闭下载" @click="emit('close')"><X /></button>
    </div>
    <div class="download-body">
      <p v-if="loading">正在获取版本…</p>
      <div v-else-if="error" role="alert">
        {{ error }} <button @click="load">重试</button>
      </div>
      <template v-else-if="items[0]">
        <strong><Smartphone /> Android v{{ items[0].version_name }}</strong>
        <img :src="qr" alt="手机下载页二维码" />
        <p>用手机浏览器扫码，登录后下载</p>
        <a
          :href="
            '/api/v1/app-updates/android/' + items[0].version_code + '/download'
          "
          download
          ><Download />下载 APK ·
          {{ (items[0].file_size / 1048576).toFixed(1) }} MB</a
        >
        <small>已安装正式版时，请直接覆盖安装。</small>
        <details open>
          <summary>版本更新记录</summary>
          <div v-for="r in items" :key="r.version_code">
            <b
              >v{{ r.version_name }} ·
              {{ new Date(r.published_at).toLocaleDateString("zh-CN") }}</b
            >
            <ul>
              <li v-for="(line, i) in r.release_notes" :key="i">{{ line }}</li>
            </ul>
          </div>
        </details>
      </template>
      <p v-else>暂未发布 Android 安装包。</p>
    </div>
  </dialog>
</template>
<style scoped>
.app-download {
  border: 0;
  border-radius: 20px;
  padding: 0;
  background: #fffdfa;
  color: #35251c;
  width: min(440px, 94vw);
  max-height: 92dvh;
  overflow: auto;
}
.app-download::backdrop {
  background: #20161170;
}
.download-body {
  padding: 22px;
  text-align: center;
  display: grid;
  justify-items: center;
  gap: 12px;
  overflow-wrap: anywhere;
}
.download-body img {
  width: 166px;
}
.download-body a,
.download-body strong {
  display: flex;
  align-items: center;
  justify-content: center;
  gap: 9px;
}
.download-body a {
  border-radius: 10px;
  color: white;
  background: #d94716;
  padding: 13px;
  width: 100%;
  text-decoration: none;
  font-weight: 600;
}
.download-body p {
  min-height: 0;
}
.download-body details {
  width: 100%;
  border-top: 1px solid #ebded3;
  text-align: left;
  font-size: 14px;
}
.download-body summary {
  cursor: pointer;
  padding: 15px 0;
  color: #b13e17;
}
.download-body ul {
  padding-left: 20px;
  margin-top: 5px;
}
@media (max-width: 640px) {
  .download-body img,
  .download-body img + p {
    display: none;
  }
}
</style>
