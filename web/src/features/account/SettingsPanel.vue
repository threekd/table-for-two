<script setup lang="ts">
import { ref } from "vue";
import { request, type Profile, type Issued } from "./api";

type Member = Profile["member"];
type Grant = {
  id: string;
  status: "active" | "revoked" | "expired" | "used";
  expires_at: string;
};
type Page<T> = { items: T[]; next_cursor: string | null };
const props = defineProps<{ profile: Profile }>();
const emit = defineEmits<{
  updated: [Profile];
  changed: [];
  revoked: [string];
}>();
const box = ref<HTMLDialogElement>(),
  tab = ref("个人资料"),
  busy = ref(false),
  error = ref(""),
  note = ref("");
const nickname = ref(""),
  avatar = ref<string | null>(null),
  name = ref(""),
  zone = ref(""),
  current = ref(""),
  password = ref("");
const people = ref<Member[]>([]),
  invites = ref<Grant[]>([]),
  membersNext = ref<string | null>(),
  inviteNext = ref<string | null>();
const link = ref(""),
  recipient = ref(""),
  until = ref("");
const labels = {
  active: "有效",
  used: "已加入",
  expired: "已过期",
  revoked: "已撤销",
};
function clear() {
  current.value =
    password.value =
    link.value =
    recipient.value =
    error.value =
    note.value =
      "";
}
function fill(p: Profile) {
  nickname.value = p.member.nickname;
  avatar.value = p.member.avatar?.id ?? null;
  name.value = p.household.name;
  zone.value = p.household.timezone;
}
async function run(fn: () => Promise<void>) {
  if (busy.value) return;
  busy.value = true;
  error.value = note.value = "";
  try {
    await fn();
  } catch (e) {
    error.value = e instanceof Error ? e.message : "请重试";
  } finally {
    busy.value = false;
  }
}
function write<T>(path: string, body?: object, method = "POST") {
  return request<T>(path, method, body, props.profile.csrf_token);
}
async function load(kind: "members" | "invitations", cursor?: string | null) {
  const path =
    "admin/" + kind + (cursor ? "?cursor=" + encodeURIComponent(cursor) : "");
  if (kind === "members") {
    const r = await request<Page<Member>>(path);
    people.value = cursor ? people.value.concat(r.items) : r.items;
    membersNext.value = r.next_cursor;
  } else {
    const r = await request<Page<Grant>>(path);
    invites.value = cursor ? invites.value.concat(r.items) : r.items;
    inviteNext.value = r.next_cursor;
  }
}
function select(t: string) {
  clear();
  tab.value = t;
  fill(props.profile);
  if (t === "家庭成员" || t === "邀请记录") {
    const members = t === "家庭成员";
    if (members) {
      people.value = [];
      membersNext.value = null;
    } else {
      invites.value = [];
      inviteNext.value = null;
    }
    run(() => load(members ? "members" : "invitations"));
  }
}
function reload() {
  run(async () => {
    const p = await request<Profile>("me");
    emit("updated", p);
    fill(p);
    note.value = "已重新加载";
  });
}
function upload(e: Event) {
  const input = e.target as HTMLInputElement;
  const file = input.files?.[0];
  if (!file) return;
  const data = new FormData();
  data.append("file", file);
  input.value = "";
  run(async () => {
    avatar.value = (await write<{ id: string }>("media", data)).id;
    note.value = "头像已预览，保存后生效";
  });
}
function save() {
  run(async () => {
    const p = props.profile;
    if (tab.value === "修改密码") {
      await write("me/password", {
        current_password: current.value,
        new_password: password.value,
      });
      box.value?.close();
      emit("changed");
      return;
    }
    if (tab.value === "个人资料") {
      const result = await write<Profile>(
        "me",
        {
          nickname: nickname.value,
          avatar_id: avatar.value,
          rev: p.member.rev,
        },
        "PATCH",
      );
      fill(result);
      emit("updated", result);
    } else {
      const household = await write<Profile["household"]>(
        "admin/household",
        { name: name.value, timezone: zone.value, rev: p.household.rev },
        "PATCH",
      );
      fill({ ...p, household });
      emit("updated", { ...p, household });
    }
    note.value = "已保存设置";
  });
}
function issue(m: Member) {
  run(async () => {
    link.value = "";
    const r = await write<Issued>("admin/members/" + m.id + "/password-resets");
    recipient.value = m.username;
    until.value = new Date(r.grant.expires_at).toLocaleString();
    link.value = location.origin + "/#reset=" + r.token;
  });
}
function copyLink() {
  run(async () => {
    await navigator.clipboard.writeText(link.value);
    note.value = "已复制链接";
  });
}
function revoke(id: string) {
  if (confirm("撤销后，该邀请链接和二维码将立即失效。确定撤销？"))
    run(async () => {
      await write("admin/invitations/" + id, undefined, "DELETE");
      emit("revoked", id);
      await load("invitations");
      note.value = "已撤销邀请";
    });
}
</script>
<template>
  <button
    @click="
      select('个人资料');
      box?.showModal();
    "
  >
    账号与设置
  </button>
  <dialog
    ref="box"
    aria-label="账号与设置"
    @close="clear"
    @cancel="busy && $event.preventDefault()"
  >
    <div class="title">
      <strong>{{ profile.household.name }}</strong><button
        :disabled="busy"
        @click="box?.close()"
      >
        关闭
      </button>
    </div>
    <nav>
      <button
        v-for="t in [
          '个人资料',
          '修改密码',
          ...(profile.member.is_admin
            ? ['家庭设置', '家庭成员', '邀请记录']
            : []),
        ]"
        :key="t"
        :aria-pressed="tab === t"
        :disabled="busy"
        @click="select(t)"
      >
        {{ t }}
      </button>
    </nav>
    <fieldset :disabled="busy">
      <template v-if="tab === '家庭成员'">
        <div v-if="link" class="grant">
          <strong>仅发送给 {{ recipient }}</strong>
          <p>单次使用，{{ until }} 前有效。关闭后无法再次查看。</p>
          <input
            readonly
            aria-label="重置链接"
            :value="link"
            @focus="($event.target as HTMLInputElement).select()"
          />
          <button @click="copyLink">复制重置链接</button>
        </div>
        <div v-for="m in people" :key="m.id" class="line">
          <span>{{ m.nickname }} · @{{ m.username }}</span
          ><small v-if="m.is_admin">管理员 · 终端恢复</small
          ><button v-else @click="issue(m)">生成重置链接</button>
        </div>
        <button
          v-if="membersNext"
          @click="run(() => load('members', membersNext))"
        >
          更多成员
        </button>
      </template>
      <template v-else-if="tab === '邀请记录'">
        <p v-if="!invites.length && !busy && !error">还没有邀请记录</p>
        <div v-for="g in invites" :key="g.id" class="line">
          <span
            >#{{ g.id }} · {{ labels[g.status] }}<br /><small
              >到期时间 {{ new Date(g.expires_at).toLocaleString() }}</small
            ></span
          ><button v-if="g.status === 'active'" @click="revoke(g.id)">
            撤销邀请
          </button>
        </div>
        <button
          v-if="inviteNext"
          @click="run(() => load('invitations', inviteNext))"
        >
          更多邀请
        </button>
      </template>
      <form v-else @submit.prevent="save">
        <template v-if="tab === '个人资料'">
          <div class="portrait">
            <img
              v-if="avatar"
              :src="'/api/v1/media/' + avatar + '/content'"
              alt="头像"
            /><b v-else>{{ profile.member.nickname.slice(0, 1) }}</b>
            <label
              >更换头像<input
                type="file"
                accept="image/jpeg,image/png,image/webp"
                @change="upload" /></label
            ><button v-if="avatar" type="button" @click="avatar = null">
              移除头像
            </button>
          </div>
          <p>登录名 · {{ profile.member.username }}</p>
          <label
            >昵称<input v-model.trim="nickname" required maxlength="40"
          /></label>
        </template>
        <template v-else-if="tab === '修改密码'">
          <p>保存后，所有设备都需要重新登录。</p>
          <label
            >当前密码<input
              v-model="current"
              type="password"
              required
              autocomplete="current-password"
          /></label>
          <label
            >新密码<input
              v-model="password"
              type="password"
              required
              minlength="12"
              maxlength="128"
              placeholder="至少 12 个字符"
              autocomplete="new-password"
          /></label>
        </template>
        <template v-else>
          <p>服务器 · {{ profile.household.server_url }}</p>
          <label
            >餐桌名称<input v-model.trim="name" required maxlength="100"
          /></label>
          <label
            >家庭时区<input
              v-model.trim="zone"
              required
              placeholder="Asia/Shanghai"
          /></label>
        </template>
        <button class="save">
          {{ tab === "修改密码" ? "修改并重新登录" : "保存设置" }}
        </button>
        <button v-if="tab !== '修改密码'" type="button" @click="reload">
          重新加载
        </button>
      </form>
    </fieldset>
    <p v-if="busy" role="status">正在处理…</p>
    <p v-if="error" role="alert">{{ error }}</p>
    <p v-if="note" role="status">{{ note }}</p>
  </dialog>
</template>
<style scoped>
dialog {
  width: min(560px, 94vw);
  max-height: 86dvh;
  border: 1px solid var(--line);
  border-radius: 20px;
  padding: 24px;
  text-align: left;
  color: inherit;
  box-shadow: 0 20px 80px #412d1a24;
}
dialog::backdrop {
  background: #2a1e194d;
}
.title,
.line,
.portrait,
nav {
  display: flex;
  align-items: center;
  gap: 8px;
  flex-wrap: wrap;
}
.title,
.line {
  justify-content: space-between;
}
.title {
  font-size: 20px;
}
nav {
  margin: 20px 0;
  gap: 3px;
}
dialog button[aria-pressed="true"],
.grant {
  color: #943b15;
  background: #fff0e4;
}
fieldset {
  border: 0;
  margin: 0;
  padding: 0;
  min-width: 0;
}
.line {
  padding: 14px 0;
  border-bottom: 1px solid var(--line);
}
label {
  display: block;
  margin: 14px 0;
  font-size: 14px;
}
input {
  display: block;
  width: 100%;
  padding: 11px;
  border: 1px solid #ddcfc3;
  border-radius: 9px;
  margin-top: 6px;
  color: inherit;
  font: inherit;
}
.portrait img,
.portrait b {
  width: 60px;
  height: 60px;
  border-radius: 50%;
  object-fit: cover;
  background: #fbebd9;
  display: grid;
  place-items: center;
  font-size: 24px;
}
.portrait label {
  flex: 1;
  min-width: 150px;
}
.grant {
  padding: 16px;
  border-radius: 12px;
}
dialog .save {
  background: var(--rust);
  color: white;
  padding: 11px 22px;
}
dialog p {
  margin: 10px 0;
}
[role="alert"] {
  color: #a22;
}
</style>
