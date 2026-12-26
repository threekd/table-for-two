<script setup lang="ts">
import { ref, computed, onMounted } from "vue";
import {
  X,
  UserRound,
  House,
  Users,
  ShieldCheck,
  Info,
  Lock,
  Copy,
  Eye,
  EyeOff,
} from "@lucide/vue";
import { version } from "../../../package.json";
import { request, ApiError, type Profile } from "./api";
import Bowls from "../../BrandBowls.vue";
import Avatar from "./MemberAvatar.vue";
import AvatarField from "./AvatarField.vue";
import ZoneField from "./ZoneField.vue";
import MembersPanel from "./MembersPanel.vue";
import AccountDialog from "./AccountDialog.vue";
const p = defineProps<{ profile: Profile; initial: string }>();
const emit = defineEmits<{ updated: [Profile]; changed: []; close: [] }>();
const admin = p.profile.member.is_admin;
const tabs = [
  { id: "个人资料", label: "个人资料", icon: UserRound, heading: "个人设置" },
  { id: "账号安全", label: "账号安全", icon: ShieldCheck },
  {
    id: "餐桌",
    label: admin ? "餐桌设置" : "餐桌信息",
    icon: House,
    heading: admin ? "家庭管理" : "我的家庭",
  },
  { id: "家庭成员", label: "家庭成员", icon: Users },
  { id: "关于", label: "关于", icon: Info },
];
const person = p.profile.member,
  family = p.profile.household;
const root = ref<HTMLDialogElement>(),
  tab = ref(p.initial),
  pending = ref<string>(),
  busy = ref(false),
  notice = ref(""),
  error = ref(""),
  conflict = ref(false);
const nickname = ref(person.nickname),
  photo = ref(person.avatar?.id ?? null),
  name = ref(family.name),
  zone = ref(family.timezone);
const pw = ref(["", "", ""]),
  visible = ref([false, false, false]),
  total = ref<number>(),
  about = ref<{ release: string; api: string }>();
const mismatch = computed(() => !!pw.value[2] && pw.value[1] !== pw.value[2]);
const dirty = computed(() =>
  tab.value === "个人资料"
    ? nickname.value !== p.profile.member.nickname ||
      photo.value !== (p.profile.member.avatar?.id ?? null)
    : tab.value === "账号安全"
      ? pw.value.some(Boolean)
      : tab.value === "餐桌" &&
        admin &&
        (name.value !== p.profile.household.name ||
          zone.value !== p.profile.household.timezone),
);
const canSave = computed(
  () =>
    dirty.value &&
    !busy.value &&
    !conflict.value &&
    (tab.value === "个人资料"
      ? !!nickname.value.trim()
      : tab.value === "餐桌"
        ? !!name.value.trim()
        : pw.value[0] &&
          pw.value[1].length >= 12 &&
          !mismatch.value &&
          pw.value[2]),
);
function fill(data: Profile) {
  nickname.value = data.member.nickname;
  photo.value = data.member.avatar?.id ?? null;
  name.value = data.household.name;
  zone.value = data.household.timezone;
  pw.value = ["", "", ""];
  visible.value = [false, false, false];
  notice.value = error.value = "";
  conflict.value = false;
}
async function run(fn: () => Promise<void>) {
  if (busy.value) return;
  busy.value = true;
  error.value = notice.value = "";
  try {
    await fn();
  } catch (e) {
    error.value = (e as Error).message;
    conflict.value = e instanceof ApiError && e.status === 409;
  } finally {
    busy.value = false;
  }
}
function load(refresh = false) {
  return run(async () => {
    if (refresh) {
      const data = await request<Profile>("me");
      fill(data);
      emit("updated", data);
    }
    if (tab.value === "餐桌")
      total.value = (
        await request<{ total: number }>("household/members?limit=1")
      ).total;
    if (tab.value === "关于") about.value = await request("about");
  });
}
function go(dest: string, discard = false) {
  if (busy.value || dest === tab.value) return;
  if (!discard && dirty.value) {
    pending.value = dest;
    return;
  }
  pending.value = undefined;
  if (!dest) {
    emit("close");
    return;
  }
  fill(p.profile);
  tab.value = dest;
  if (dest === "餐桌" || dest === "关于") load();
}
function save() {
  if (!canSave.value) return;
  run(async () => {
    const token = p.profile.csrf_token;
    if (tab.value === "账号安全") {
      await request(
        "me/password",
        "POST",
        { current_password: pw.value[0], new_password: pw.value[1] },
        token,
      );
      emit("changed");
      return;
    }
    let updated: Profile;
    if (tab.value === "个人资料") {
      updated = await request<Profile>(
        "me",
        "PATCH",
        {
          rev: p.profile.member.rev,
          nickname: nickname.value.trim(),
          avatar_id: photo.value,
        },
        token,
      );
    } else {
      const household = await request<Profile["household"]>(
        "admin/household",
        "PATCH",
        {
          rev: p.profile.household.rev,
          name: name.value.trim(),
          timezone: zone.value,
        },
        token,
      );
      updated = { ...p.profile, household };
    }
    fill(updated);
    emit("updated", updated);
    notice.value = "已保存修改";
  });
}
async function copy() {
  try {
    await navigator.clipboard.writeText(p.profile.household.server_url);
    notice.value = "已复制服务器地址";
  } catch {
    error.value = "请选中地址手动复制";
  }
}
onMounted(() => {
  root.value!.showModal();
  load(true);
});
</script>
<template>
  <dialog
    class="acct-panel"
    ref="root"
    aria-label="设置"
    @cancel.prevent="go('')"
    @dragover.prevent
    @drop.prevent
  >
    <div class="acct-head">
      <h2>设置</h2>
      <button :disabled="busy" aria-label="关闭设置" @click="go('')">
        <X />
      </button>
    </div>
    <div class="acct-layout">
      <nav class="acct-nav" aria-label="设置页面">
        <template v-for="t in tabs" :key="t.id">
          <small v-if="t.heading">{{ t.heading }}</small>
          <button
            :aria-pressed="tab === t.id"
            :disabled="busy"
            @click="go(t.id)"
          >
            <component :is="t.icon" />{{ t.label }}
          </button>
        </template>
      </nav>
      <div class="acct-main">
        <div v-if="error" role="alert" class="acct-message">
          {{ error }}
          <button
            v-if="conflict || !dirty"
            :disabled="busy"
            @click="load(true)"
          >
            {{ conflict ? "放弃本地修改并重新加载" : "重新加载" }}
          </button>
        </div>
        <MembersPanel
          v-if="tab === '家庭成员'"
          :profile="profile"
          @busy="busy = $event"
        />
        <template v-else>
          <form
            class="acct-content"
            id="acct-edit"
            :key="tab"
            @submit.prevent="save"
            :inert="busy"
          >
            <template v-if="tab === '个人资料'">
              <div class="acct-title">
                <h2>个人资料</h2>
                <p>管理你的头像和家庭中的显示名称。</p>
              </div>
              <AvatarField
                :preset="profile.member.avatar_preset"
                :csrf="profile.csrf_token"
                :id="profile.member.id"
                v-model="photo"
                :blocked="busy"
                @busy="busy = $event"
                @error="
                  error = $event;
                  notice = '';
                "
                @notice="notice = $event"
              />
              <label class="acct-row"
                >昵称<input v-model="nickname" required maxlength="40"
              /></label>
              <div class="acct-row">
                用户名
                <div>
                  <div class="acct-locked">
                    {{ profile.member.username }}<Lock />
                  </div>
                  <small>用于登录，创建后不可修改。</small>
                </div>
              </div>
              <div class="acct-row">
                身份
                <div>
                  <span class="acct-badge" :class="{ gold: admin }">{{
                    admin ? "管理员" : "家庭成员"
                  }}</span>
                </div>
              </div>
            </template>
            <template v-else-if="tab === '账号安全'">
              <div class="acct-title">
                <h2>账号安全</h2>
                <p>管理你的登录密码。</p>
              </div>
              <div class="acct-identity">
                <Avatar
                  :id="profile.member.id"
                  :preset="profile.member.avatar_preset"
                  :photo="profile.member.avatar?.id"
                />
                <div>
                  <strong>{{ profile.member.nickname }}</strong><small
                    >@{{ profile.member.username }}</small
                  >
                </div>
              </div>
              <input
                hidden
                autocomplete="username"
                :value="profile.member.username"
              />
              <div
                class="acct-row"
                v-for="(label, i) in ['当前密码', '新密码', '确认新密码']"
                :key="i"
              >
                <label :for="'pw-' + i">{{ label }}</label>
                <div class="acct-password">
                  <input
                    :id="'pw-' + i"
                    required
                    :type="visible[i] ? 'text' : 'password'"
                    v-model="pw[i]"
                    :autocomplete="i ? 'new-password' : 'current-password'"
                    :minlength="i ? 12 : 1"
                    maxlength="128"
                    :placeholder="i === 1 ? '至少 12 个字符' : ''"
                  />
                  <button
                    type="button"
                    :aria-label="(visible[i] ? '隐藏' : '显示') + label"
                    @click="visible[i] = !visible[i]"
                  >
                    <EyeOff v-if="visible[i]" /><Eye v-else />
                  </button>
                  <small role="alert" v-if="i === 2 && mismatch"
                    >两次输入的新密码不一致</small
                  >
                </div>
              </div>
              <p class="acct-info">
                <Info />修改成功后，此账号的所有设备都需要重新登录。
              </p>
              <small v-if="admin"
                >管理员忘记密码时，可通过服务器终端恢复。</small
              >
            </template>
            <template v-else-if="tab === '餐桌'">
              <div class="acct-title">
                <h2>{{ admin ? "餐桌设置" : "餐桌信息" }}</h2>
                <p>{{ admin ? "管理" : "查看" }}家庭成员共用的餐桌信息。</p>
              </div>
              <div class="acct-banner">
                <Bowls />
                <div>
                  <strong>{{ name.trim() || "未命名餐桌" }}</strong><small
                    v-if="total"
                    >{{ total }} 位家庭成员</small
                  >
                </div>
              </div>
              <label class="acct-row"
                >餐桌名称<input
                  v-model="name"
                  :readonly="!admin"
                  required
                  maxlength="100"
              /></label>
              <div class="acct-row">
                家庭时区
                <div>
                  <ZoneField v-if="admin" v-model="zone" /><span v-else>{{
                    zone
                  }}</span>
                  <small>{{
                    zone === profile.household.timezone
                      ? "用于判断今天的餐次及日期归属。"
                      : "修改仅影响今后的日期判断，已有餐次和食记日期保持不变。"
                  }}</small>
                </div>
              </div>
              <div class="acct-row">
                服务器地址
                <div class="acct-locked">
                  <input
                    aria-label="服务器地址"
                    readonly
                    :value="profile.household.server_url"
                    @focus="($event.target as HTMLInputElement).select()"
                  /><button type="button" @click="copy"><Copy />复制</button>
                </div>
              </div>
            </template>
            <template v-else>
              <div class="acct-title"><h2>关于</h2></div>
              <div class="acct-brand">
                <Bowls />
                <h2>Table for Two</h2>
                <small>{{ profile.household.name }}</small>
              </div>
              <div class="acct-row">
                Web 管理端<span>{{ version }}</span>
              </div>
              <div class="acct-row">
                服务端版本<span>{{ about?.release || "—" }}</span>
              </div>
              <div class="acct-row">
                API 版本<span>{{ about?.api || "—" }}</span>
              </div>
              <div class="acct-row">
                服务器地址<span>{{ profile.household.server_url }}</span>
              </div>
            </template>
            <p role="status" v-if="notice">{{ notice }}</p>
          </form>
          <div
            class="acct-actions"
            v-if="tab !== '关于' && (tab !== '餐桌' || admin)"
          >
            <button class="bordered" :disabled="busy" @click="fill(profile)">
              取消
            </button>
            <button class="accent" form="acct-edit" :disabled="!canSave">
              {{ tab === "账号安全" ? "修改密码" : "保存修改" }}
            </button>
          </div>
        </template>
      </div>
    </div>
    <AccountDialog
      v-if="pending !== undefined"
      title="放弃未保存的修改？"
      @close="pending = undefined"
    >
      当前页面的修改尚未保存。
      <template #actions
        ><button class="acct-danger" @click="go(pending!, true)">
          放弃修改</button
        ><button class="accent" @click="pending = undefined">
          继续编辑
        </button></template
      >
    </AccountDialog>
  </dialog>
</template>
