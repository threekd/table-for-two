<script setup lang="ts">
import AppDownload from "./AppDownload.vue";
import { Download } from "@lucide/vue";
const downloading = ref(false);
import AuthShell from "./AuthShell.vue";
import SecretField from "./SecretField.vue";
import ZoneField from "./ZoneField.vue";
import Bowls from "../../BrandBowls.vue";
import { Check, ShieldCheck, Clock } from "@lucide/vue";
import SettingsPanel from "./SettingsPanel.vue";
import { expired, changeSession } from "./api";
import { ref, onMounted, onBeforeUnmount, watchEffect } from "vue";
import { UserRound, House, Info, LogOut, ChevronRight } from "@lucide/vue";
import Avatar from "./MemberAvatar.vue";
import "./settings.css";
const settings = ref("");
function openSettings(tab: string, close: () => void) {
  close();
  settings.value = tab;
}
import Studio from "../editor/RecipeStudio.vue";
import {
  request,
  ApiError,
  type Invitation,
  type Auth,
  type Profile,
} from "./api";

const props = defineProps<{
  download: boolean;
  empty: boolean;
  token: string;
  resetToken: string;
}>();
const emit = defineEmits<{ downloaded: []; consumed: [] }>();
const mode = ref<"reset" | "create" | "join" | "login">(
  props.empty
    ? "create"
    : props.resetToken
      ? "reset"
      : props.token
        ? "join"
        : "login",
);
const second = ref(false),
  confirm = ref(""),
  invalid = ref(false),
  help = ref<HTMLDialogElement>(),
  codeHelp = ref(false);
let welcomeTimer: number | undefined;
onBeforeUnmount(() => clearTimeout(welcomeTimer));
function goStep(next: boolean) {
  error.value = "";
  second.value = next;
  codeHelp.value = false;
}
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
  invitation = ref<Invitation>();
const host = location.host;
const date = (s: string) =>
  new Date(s).toLocaleString("zh-CN", { hour12: false });
const notice = ref("");
watchEffect(() => {
  if (profile.value) return;
  const titles = {
    login: "登录",
    create: second.value ? "创建管理员账号" : "创建餐桌",
    join: "加入餐桌",
    reset: "重置密码",
  };
  const title = invalid.value ? "链接已失效" : titles[mode.value];
  document.title = loading.value ? "Table for Two" : `${title} · Table for Two`;
});
function sessionExpired() {
  if (profile.value) {
    reset();
    error.value = "登录已失效，请重新登录。已暂存的草稿可在原账号恢复。";
  }
}
onMounted(() => expired.addEventListener("expired", sessionExpired));
onBeforeUnmount(() => expired.removeEventListener("expired", sessionExpired));
function reset() {
  downloading.value = false;
  clearTimeout(welcomeTimer);
  goStep(false);
  invalid.value = false;
  confirm.value = "";
  name.value = "";
  changeSession();
  notice.value = "";
  profile.value = undefined;
  invitation.value = undefined;
  username.value = "";
  password.value = "";
  code.value = "";
  settings.value = "";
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
    if (e instanceof ApiError) {
      if (e.code === "already_initialized") {
        reset();
        notice.value = "餐桌已创建，请登录。";
        return;
      }
      if (e.code === "grant_unavailable") {
        if (mode.value === "create") {
          goStep(false);
          error.value = "初始化码无效，请核对后重试。";
          return;
        }
        invalid.value = true;
        password.value = confirm.value = "";
        error.value =
          mode.value === "join"
            ? "邀请已失效，请联系餐桌管理员重新生成邀请。"
            : "重置链接已失效，请联系管理员重新获取。";
        return;
      }
    }
    error.value = e instanceof Error ? e.message : "请重新尝试";
  } finally {
    busy.value = false;
    loading.value = false;
  }
}
function inspect() {
  return run(async () => {
    if (props.empty || props.resetToken) return;
    try {
      profile.value = await request<Profile>("me");
      changeSession(profile.value.household.instance_key);
    } catch (e) {
      if (!(e instanceof ApiError && e.status === 401)) throw e;
    }
    if (props.token && profile.value) {
      notice.value = "当前已登录，请在其他浏览器打开邀请链接创建新账号。";
      emit("consumed");
      return;
    }
    if (props.token && !profile.value) {
      invitation.value = await request<Invitation>(
        "invitations/inspect",
        "POST",
        { token: props.token },
      );
    }
  });
}
onMounted(inspect);
function submit() {
  error.value = "";
  notice.value = "";
  if (mode.value === "create" && !second.value) {
    if (!name.value.trim() || !code.value.trim()) {
      error.value = "请填写初始化码和餐桌名称。";
      return;
    }
    goStep(true);
    return;
  }
  if (mode.value !== "reset" && !username.value.trim()) {
    error.value = "请填写用户名。";
    return;
  }
  if (mode.value !== "login") {
    if ([...password.value].length < 12) {
      error.value = "密码至少需要 12 个字符。";
      return;
    }
    if (confirm.value !== password.value) {
      error.value = "两次输入的密码不一致。";
      return;
    }
  }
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
    const created = mode.value === "create";
    reset();
    if (created) {
      notice.value =
        result.self.household.name + "创建成功，欢迎使用 Table for Two";
      welcomeTimer = window.setTimeout(() => (notice.value = ""), 4000);
    }
    profile.value = result.self;
    changeSession(result.self.household.instance_key);
  });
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
  <Studio v-if="profile" :profile="profile">
    <template #default="{ close }">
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
      <button @click="openSettings('个人资料', close)">
        <UserRound />个人设置<ChevronRight />
      </button>
      <button @click="openSettings('餐桌', close)">
        <House />{{ profile.member.is_admin ? "家庭管理" : "我的家庭"
        }}<ChevronRight />
      </button>
      <button
        @click="
          close();
          downloading = true;
        "
      >
        <Download />下载 App<ChevronRight />
      </button>
      <button @click="openSettings('关于', close)">
        <Info />关于 Table for Two<ChevronRight />
      </button>
      <button class="acct-logout" :disabled="busy" @click="logout">
        <LogOut />退出登录
      </button>
      <div v-if="error" role="alert">{{ error }}</div>
    </template>
    <template #welcome
      ><button v-if="profile.member.is_admin" @click="settings = '家庭成员'">
        邀请家庭成员 →
      </button></template
    ><template #settings
      ><div v-if="notice" role="status" class="auth-toast">
        {{ notice }}<button @click="notice = ''">知道了</button>
      </div>
      <AppDownload
        v-if="downloading || download"
        @close="
          downloading = false;
          emit('downloaded');
        " />
      <SettingsPanel
        v-if="settings"
        :initial="settings"
        :profile="profile"
        @close="settings = ''"
        @updated="profile = $event"
        @changed="
          reset();
          notice = '密码已修改，请重新登录。';
        "
    /></template>
  </Studio>
  <AuthShell v-else-if="!loading">
    <template v-if="invalid || (mode === 'join' && !invitation)">
      <h1>{{ invalid ? "链接已失效" : "无法读取邀请" }}</h1>
      <p role="alert">{{ error }}</p>
      <button v-if="!invalid" class="auth-primary" @click="inspect">
        重试
      </button>
      <button class="auth-link" @click="reset">返回登录</button>
    </template>
    <form v-else :key="mode" @submit.prevent="submit">
      <fieldset :disabled="busy">
        <div>
          <h1>
            {{
              mode === "create"
                ? second
                  ? "创建管理员账号"
                  : "创建我们的餐桌"
                : mode === "join"
                  ? "加入餐桌"
                  : mode === "reset"
                    ? "重置密码"
                    : "欢迎回来"
            }}
          </h1>
          <p v-if="mode !== 'create'">
            {{
              mode === "join"
                ? "你收到了一份餐桌邀请"
                : mode === "reset"
                  ? "请为你的账号设置新密码。"
                  : "登录你的餐桌"
            }}
          </p>
        </div>
        <div v-if="mode === 'create'" class="auth-steps" :class="{ second }">
          <b><Check v-if="second" /><template v-else>1</template></b
          >设置餐桌
          <hr />
          <b>2</b><span>创建管理员</span>
        </div>
        <p v-if="notice" role="status">{{ notice }}</p>
        <template v-if="mode === 'create' && !second">
          <div>
            <SecretField
              id="code"
              v-model="code"
              label="初始化码"
              hint="请输入服务器初始化码"
              autocomplete="off"
            />
            <button
              type="button"
              class="auth-link end"
              :aria-expanded="codeHelp"
              @click="codeHelp = !codeHelp"
            >
              在哪里获取初始化码？
            </button>
            <small v-if="codeHelp"
              >请在服务器终端查看首次部署生成的一次性初始化码。请勿转发或截图分享。</small
            >
          </div>
          <div>
            <label for="table-name">餐桌名称</label
            ><input
              v-model="name"
              id="table-name"
              placeholder="例如：我们的厨房"
              required
              maxlength="100"
            />
            <small>将在 Web 和 App 中共同显示</small>
          </div>
          <div>
            <label>家庭时区</label><ZoneField v-model="timezone" /><small
              >默认使用设备时区，可随时修改</small
            >
          </div>
        </template>
        <template v-else>
          <div v-if="mode === 'create'" class="auth-summary">
            <Bowls /><strong>{{ name }}</strong
            ><span>{{ timezone }}</span>
          </div>
          <div v-if="mode === 'join' && invitation" class="auth-summary">
            <Bowls />
            <div>
              <strong>{{ invitation.household_name }}</strong>
              <div>{{ host }}</div>
              <small><Clock /> 有效至 {{ date(invitation.expires_at) }}</small>
            </div>
          </div>
          <div v-if="mode === 'reset'" class="auth-summary">
            <ShieldCheck />
            <div>
              <strong>当前服务器</strong>
              <div>{{ host }}</div>
            </div>
          </div>
          <div v-if="mode !== 'reset'">
            <label for="username">用户名</label>
            <input
              id="username"
              autocomplete="username"
              required
              maxlength="40"
              v-model="username"
              :placeholder="
                mode === 'join' ? '设置你的登录用户名' : '请输入用户名'
              "
            />
            <small v-if="mode === 'create'">用于登录，创建后不可修改。</small>
          </div>
          <div>
            <SecretField
              id="password"
              v-model="password"
              :label="
                mode === 'login'
                  ? '密码'
                  : mode === 'reset'
                    ? '新密码'
                    : '设置密码'
              "
              :hint="mode === 'login' ? '请输入密码' : '至少 12 个字符'"
              :autocomplete="
                mode === 'login' ? 'current-password' : 'new-password'
              "
            />
            <button
              v-if="mode === 'login'"
              type="button"
              class="auth-link end"
              @click="help?.showModal()"
            >
              忘记密码？
            </button>
          </div>
          <SecretField
            v-if="mode !== 'login'"
            id="confirm"
            v-model="confirm"
            :label="mode === 'reset' ? '确认新密码' : '确认密码'"
            :hint="mode === 'reset' ? '请再次输入新密码' : '请再次输入密码'"
            autocomplete="new-password"
          />
          <small v-if="mode === 'create'">首个账号将成为餐桌管理员。</small>
          <small v-if="mode === 'reset'"
            ><Info /> 密码重置成功后，所有设备都需要重新登录。</small
          >
        </template>
        <div v-if="error" role="alert">{{ error }}</div>
        <div class="auth-actions">
          <button
            v-if="second"
            type="button"
            class="auth-back"
            @click="goStep(false)"
          >
            上一步
          </button>
          <button type="submit" class="auth-primary">
            {{
              busy
                ? "请稍候…"
                : mode === "create"
                  ? second
                    ? "创建餐桌"
                    : "下一步"
                  : mode === "join"
                    ? "加入餐桌"
                    : mode === "reset"
                      ? "确认重置密码"
                      : "登录"
            }}
          </button>
        </div>
        <button
          v-if="mode === 'join' || mode === 'reset'"
          type="button"
          class="auth-link"
          @click="reset"
        >
          {{ mode === "join" ? "已有账号？去登录" : "返回登录" }}
        </button>
      </fieldset>
    </form>
    <dialog v-if="mode === 'login'" ref="help" aria-label="忘记密码">
      <h2>忘记密码？</h2>
      <strong>我是家庭成员</strong>
      <p>请联系餐桌管理员，在「家庭成员」中为你生成密码重置链接。</p>
      <strong>我是管理员</strong>
      <p>请通过服务器终端恢复管理员账号。</p>
      <details>
        <summary>查看恢复说明</summary>
        在运行服务的环境中核对数据库路径，执行
        <code>python -m app.reset_admin</code>，按提示输入两次新密码。使用项目
        Docker Compose 部署时，在部署目录运行
        <code>docker compose -p tft exec app python -m app.reset_admin</code>。
      </details>
      <button class="auth-primary" @click="help?.close()">知道了</button>
    </dialog>
  </AuthShell>
</template>
