<script setup lang="ts">
import { ref, computed, nextTick } from "vue";
import { ChevronDown, Clock, Check } from "@lucide/vue";
const zone = defineModel<string>({ required: true });
const local = Intl.DateTimeFormat().resolvedOptions().timeZone;
const aliases: Record<string, string> = {
  "Asia/Shanghai": "北京时间 上海 中国",
  "Asia/Hong_Kong": "香港",
  "Asia/Singapore": "新加坡",
  "Asia/Tokyo": "东京",
  "Asia/Taipei": "台北",
  "Asia/Seoul": "首尔",
  "Europe/London": "伦敦",
  "America/New_York": "纽约",
  "America/Los_Angeles": "洛杉矶",
  "Europe/Paris": "巴黎",
  "Europe/Berlin": "柏林",
  "Australia/Sydney": "悉尼",
  "America/Toronto": "多伦多",
  "Asia/Bangkok": "曼谷",
  UTC: "协调世界时",
};
const zones = Array.from(
  new Set([
    zone.value,
    ...Object.keys(aliases),
    local,
    ...(Intl.supportedValuesOf?.("timeZone") ?? []),
  ]),
);
const query = ref(""),
  open = ref(false),
  search = ref<HTMLInputElement>();
const hits = computed(() =>
  zones.filter((z) =>
    (z + " " + aliases[z])
      .toLowerCase()
      .includes(query.value.trim().toLowerCase()),
  ),
);
function label(z: string) {
  return (aliases[z] ? aliases[z].split(" ")[0] + " · " : "") + z;
}
function offset(z: string) {
  try {
    return new Intl.DateTimeFormat("zh-CN", {
      timeZone: z,
      timeZoneName: "longOffset",
    })
      .formatToParts(new Date())
      .find((t) => t.type === "timeZoneName")
      ?.value.replace("GMT", "UTC");
  } catch {
    return "";
  }
}
function select(z: string) {
  zone.value = z;
  open.value = false;
}
async function toggle() {
  open.value = !open.value;
  query.value = "";
  await nextTick();
  search.value?.focus();
}
</script>
<template>
  <div
    class="acct-zone"
    @keydown.esc.stop.prevent="open = false"
    @focusout="
      !($event.currentTarget as HTMLElement).contains(
        $event.relatedTarget as Node | null,
      ) && (open = false)
    "
  >
    <button
      type="button"
      aria-label="家庭时区"
      :aria-expanded="open"
      class="bordered"
      @click="toggle"
    >
      <Clock />{{ label(zone) }}<ChevronDown />
    </button>
    <div class="acct-zone-list" v-if="open" @mousedown.prevent>
      <input
        type="search"
        ref="search"
        v-model="query"
        placeholder="搜索城市或时区"
        @keydown.enter.prevent="hits.length && select(hits[0])"
      />
      <button type="button" @click="select(local)">
        使用本机时区 · {{ local }}
      </button>
      <div>
        <button
          v-for="z in hits"
          :key="z"
          type="button"
          :aria-pressed="zone === z"
          @click="select(z)"
        >
          <Check v-if="zone === z" />{{ label(z)
          }}<small>{{ offset(z) }}</small>
        </button>
        <p v-if="!hits.length">未找到时区，请尝试英文城市名。</p>
      </div>
    </div>
  </div>
</template>
