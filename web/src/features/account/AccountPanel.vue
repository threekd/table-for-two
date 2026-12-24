<script setup lang="ts">
import SettingsPanel from "./SettingsPanel.vue";
import { expired, changeSession } from "./api";
import { ref, onMounted, onBeforeUnmount } from "vue";
import QRCode from "qrcode";
import Studio from "../editor/RecipeStudio.vue";
import {
  request,
  ApiError,
  type Invitation,
  type Issued,
  type Auth,
  type Profile,
} from "./api";

const props = defineProps<{
  empty: boolean;
  token: string;
  resetToken: string;
}>();
const emit = defineEmits<{ consumed: [] }>();
const mode = ref<"reset" | "create" | "join" | "login">(
  props.empty
    ? "create"
    : props.resetToken
      ? "reset"
      : props.token
        ? "join"
        : "login",
);
const code = ref(""),
  name = ref(""),
  timezone = ref(
    Intl.DateTimeFormat().resolvedOptions().timeZone || "Asia/Shanghai",
  );
const username = ref(""),
  password = ref(""),
  error = ref(""),
  busy = ref(false),
  loading = ref(true);
const profile = ref<Profile>(),
  invitation = ref<Invitation>(),
  link = ref(""),
  qr = ref(""),
  expires = ref(""),
  copied = ref(false);
const activeInvite = ref("");
const host = location.host;
const date = (s: string) => new Date(s).toLocaleString();
const notice = ref("");
function sessionExpired() {
  if (profile.value) {
    reset();
    error.value = "登录已失效，请重新登录。已暂存的草稿可在原账号恢复。";
  }
}
onMounted(() => expired.addEventListener("expired", sessionExpired));
onBeforeUnmount(() => expired.removeEventListener("expired", sessionExpired));
function reset() {
  changeSession();
  notice.value = "";
  profile.value = undefined;
  invitation.value = undefined;
  username.value = "";
  password.value = "";
  code.value = "";
  link.value = "";
  qr.value = "";
  copied.value = false;
  mode.value = "login";
  emit("consumed");
}
async function run(action: () => Promise<void>) {
  if (busy.value) return;
  busy.value = true;
  error.value = "";
  try {
    await action();
  } catch (e) {
    if (e instanceof ApiError && e.status === 401 && profile.value) reset();
    error.value = e instanceof Error ? e.message : "请重新尝试";
  } finally {
    busy.value = false;
    loading.value = false;
  }
}
onMounted(() =>
  run(async () => {
    if (props.empty || props.resetToken) return;
    try {
      profile.value = await request<Profile>("me");
      changeSession(profile.value.household.instance_key);
    } catch (e) {
      if (!(e instanceof ApiError && e.status === 401)) throw e;
    }
    if (props.token && !profile.value) {
      invitation.value = await request<Invitation>(
        "invitations/inspect",
        "POST",
        { token: props.token },
      );
    }
  }),
);
function submit() {
  return run(async () => {
    if (mode.value === "reset") {
      await request("password-resets/consume", "POST", {
        token: props.resetToken,
        new_password: password.value,
      });
      reset();
      notice.value = "密码已重置，请使用新密码登录。";
      return;
    }
    const body = {
      username: username.value,
      password: password.value,
      client_kind: "web",
    };
    const result =
      mode.value === "create"
        ? await request<Auth>("bootstrap", "POST", {
            ...body,
            bootstrap_code: code.value.trim(),
            household_name: name.value,
            timezone: timezone.value,
          })
        : mode.value === "join"
          ? await request<Auth>("invitations/redeem", "POST", {
              ...body,
              token: props.token,
            })
          : await request<Auth>("sessions", "POST", body);
    reset();
    profile.value = result.self;
    changeSession(result.self.household.instance_key);
  });
}
function issue() {
  return run(async () => {
    const result = await request<Issued>(
      "admin/invitations",
      "POST",
      undefined,
      profile.value?.csrf_token,
    );
    activeInvite.value = result.grant.id;
    link.value = location.origin + "/#invite=" + result.token;
    expires.value = date(result.grant.expires_at);
    copied.value = false;
    qr.value = "";
    qr.value = await QRCode.toDataURL(link.value, {
      width: 220,
      margin: 2,
      color: { dark: "#38251e" },
    });
  });
}
async function copy() {
  try {
    await navigator.clipboard.writeText(link.value);
    copied.value = true;
  } catch {
    error.value = "请手动复制下方的邀请链接";
  }
}
function logout() {
  return run(async () => {
    await request<void>(
      "sessions/current",
      "DELETE",
      undefined,
      profile.value?.csrf_token,
    );
    reset();
  });
}
</script>
<template>
  <p v-if="loading">正在检查登录状态…</p>
  <Studio v-else-if="profile" :profile="profile">
    <p>
      {{ profile.member.nickname }} ·
      {{ profile.member.is_admin ? "管理员" : "家庭成员" }}
    </p>
    <SettingsPanel
      :profile="profile"
      @updated="profile = $event"
      @changed="
        reset();
        notice = '密码已修改，请重新登录。';
      "
      @revoked="
        (id) => {
          if (id === activeInvite) {
            link = '';
            qr = '';
          }
        }
      "
    />
    <div v-if="profile.member.is_admin">
      <button v-if="!link" :disabled="busy" @click="issue">邀请加入餐桌</button>
      <template v-else>
        <img v-if="qr" :src="qr" alt="单次邀请二维码" />
        <p>扫码或打开链接加入，仅限一人<br />{{ expires }} 前有效</p>
        <input
          readonly
          aria-label="邀请链接"
          :value="link"
          @focus="($event.target as HTMLInputElement).select()"
        />
        <button @click="copy">{{ copied ? "已复制" : "复制邀请链接" }}</button>
        <button
          class="secondary"
          @click="
            link = '';
            qr = '';
          "
        >
          收起邀请
        </button>
      </template>
    </div>
    <button class="secondary" :disabled="busy" @click="logout">退出登录</button>
    <div v-if="error" role="alert">{{ error }}</div>
  </Studio>
  <template v-else>
    <h1>
      {{
        mode === "create"
          ? "创建我们的餐桌"
          : mode === "join"
            ? "加入餐桌"
            : mode === "reset"
              ? "重置密码"
              : "欢迎回来"
      }}
    </h1>
    <p v-if="notice" role="status">{{ notice }}</p>
    <p v-if="mode === 'reset'">
      确认当前服务器为 {{ host }}。重置后所有设备需要重新登录。
    </p>
    <p v-if="mode === 'login'">
      忘记密码？请向管理员索取重置链接。管理员可通过服务器终端恢复。
    </p>
    <p v-if="invitation && mode === 'join'">
      {{ invitation.household_name }} · {{ host }}<br />{{
        date(invitation.expires_at)
      }}
      前有效
    </p>
    <form v-if="mode !== 'join' || invitation" @submit.prevent="submit">
      <fieldset :disabled="busy">
        <template v-if="mode === 'create'">
          <label
            >初始化码<input
              v-model="code"
              type="password"
              autocomplete="off"
              required
              placeholder="由部署者提供"
          /></label>
          <label
            >餐桌名称<input
              v-model="name"
              maxlength="100"
              required
              placeholder="两个人的小厨房"
          /></label>
          <label
            >家庭时区<input
              v-model="timezone"
              required
              placeholder="Asia/Shanghai"
          /></label>
        </template>
        <label v-if="mode !== 'reset'"
          >用户名<input
            v-model="username"
            autocomplete="username"
            required
            maxlength="40"
        /></label>
        <label
          >{{ mode === "login" ? "密码" : "设置密码"
          }}<input
            v-model="password"
            type="password"
            :autocomplete="
              mode === 'login' ? 'current-password' : 'new-password'
            "
            required
            :minlength="mode === 'login' ? 1 : 12"
            maxlength="128"
            :placeholder="mode === 'login' ? '请输入密码' : '至少 12 个字符'"
        /></label>
        <button>
          {{
            busy
              ? "正在提交…"
              : mode === "create"
                ? "创建餐桌"
                : mode === "join"
                  ? "创建账号并加入"
                  : mode === "reset"
                    ? "确认重置密码"
                    : "登录"
          }}
        </button>
      </fieldset>
    </form>
    <button
      v-if="mode === 'join' || mode === 'reset'"
      class="secondary"
      :disabled="busy"
      @click="
        reset();
        error = '';
      "
    >
      已有账号，去登录
    </button>
  </template>
  <div v-if="error && !profile" role="alert">{{ error }}</div>
</template>
<style scoped>
fieldset {
  border: 0;
  padding: 0;
  margin: 0;
  min-width: 0;
}
label {
  display: block;
  text-align: left;
  margin-top: 14px;
  font-size: 14px;
  font-weight: 600;
}
input {
  margin-top: 6px;
  box-sizing: border-box;
  border: 1px solid #d6c6bc;
  background: #fff;
  border-radius: 10px;
  color: inherit;
  padding: 12px;
  width: 100%;
  font-size: 16px;
}
input:focus-visible {
  outline: 2px solid #a86545;
}
.secondary {
  background: transparent;
  color: #755844;
  padding: 8px;
  margin-top: 12px;
  font-size: 14px;
}
.secondary:hover {
  background: #f5ece2;
}
[role="alert"] {
  color: #9b3726;
  margin-top: 16px;
}
img {
  max-width: 100%;
}
@media (max-height: 820px) {
  label {
    margin-top: 9px;
  }
  input {
    padding: 9px 12px;
    margin-top: 4px;
  }
}
</style>
