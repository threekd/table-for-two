<script setup lang="ts">
import { ref, computed, onMounted, onBeforeUnmount, watch } from "vue";
import { Plus, Mail, ChevronDown, Copy, Info, CheckCircle2 } from "@lucide/vue";
import QRCode from "qrcode";
import { request, ApiError, type Profile, type Issued } from "./api";
import Avatar from "./MemberAvatar.vue";
import AccountDialog from "./AccountDialog.vue";
import Bowls from "../../BrandBowls.vue";
const p = defineProps<{ profile: Profile }>();
const emit = defineEmits<{ busy: [boolean] }>();
const admin = p.profile.member.is_admin;
type Member = {
  id: string;
  nickname: string;
  username?: string;
  avatar?: { id: string } | null;
  avatar_preset?: string | null;
  avatar_id?: string | null;
  is_admin?: boolean;
};
type Grant = {
  id: string;
  status: "active" | "used" | "revoked" | "expired";
  created_at: string;
  expires_at: string;
};
type Page<T> = { items: T[]; next_cursor: string | null; total?: number };
const statuses = {
  active: "待加入",
  used: "已使用",
  revoked: "已撤销",
  expired: "已过期",
};
const people = ref<Member[]>([]),
  count = ref(0),
  cursor = ref<string | null>(null);
const history = ref<Grant[]>([]),
  next = ref<string | null>(null),
  active = ref<Grant[]>([]);
const busy = ref(false),
  error = ref(""),
  note = ref(""),
  panel = ref(""),
  replace = ref(true);
const link = ref(""),
  qr = ref(""),
  expires = ref(""),
  copied = ref(false),
  target = ref<Member>(),
  grantId = ref(""),
  back = ref(false);
const clock = ref(Date.now());
const date = (stamp: string) =>
  new Date(stamp).toLocaleString("zh-CN", { hour12: false });
const expired = computed(
  () => !!expires.value && Date.parse(expires.value) <= clock.value,
);
const state = (g: Grant) =>
  g.status === "active" && Date.parse(g.expires_at) <= clock.value
    ? "expired"
    : g.status;
const records = computed(() => [
  ...new Map(
    [...active.value, ...history.value].map((g) => [g.id, g]),
  ).values(),
]);
let alive = true,
  checking = false;
watch(busy, (v) => emit("busy", v), { flush: "sync" });
function write<T>(path: string, body?: object, method = "POST") {
  return request<T>(path, method, body, p.profile.csrf_token);
}
async function run(fn: () => Promise<void>) {
  if (busy.value) return;
  busy.value = true;
  note.value = error.value = "";
  try {
    await fn();
  } catch (e) {
    error.value = (e as Error).message;
    if (e instanceof ApiError && e.status === 409) {
      clear();
      await refresh().catch(() => {});
    }
  } finally {
    busy.value = false;
  }
}
async function members(more = false) {
  const result = await request<Page<Member>>(
    (admin ? "admin" : "household") +
      "/members?limit=30" +
      (more && cursor.value
        ? "&cursor=" + encodeURIComponent(cursor.value)
        : ""),
  );
  people.value = more ? [...people.value, ...result.items] : result.items;
  cursor.value = result.next_cursor;
  count.value = result.total ?? people.value.length;
}
async function invites(more = false) {
  const result = await request<Page<Grant>>(
    "admin/invitations?limit=5" +
      (more && next.value ? "&cursor=" + encodeURIComponent(next.value) : ""),
  );
  history.value = more ? [...history.value, ...result.items] : result.items;
  next.value = result.next_cursor;
}
async function valid() {
  const grants: Grant[] = [];
  let path = "admin/invitations?active_only=true&limit=100";
  while (path) {
    const result: Page<Grant> = await request<Page<Grant>>(path);
    grants.push(...result.items);
    path = result.next_cursor
      ? "admin/invitations?active_only=true&limit=100&cursor=" +
        encodeURIComponent(result.next_cursor)
      : "";
  }
  return grants;
}
async function refresh() {
  await members();
  if (admin) {
    active.value = await valid();
    await invites();
  }
}
function clear() {
  panel.value = link.value = qr.value = expires.value = grantId.value = "";
  target.value = undefined;
  copied.value = back.value = false;
}
function close() {
  if (busy.value) return;
  error.value = "";
  if (back.value) {
    back.value = false;
    panel.value = "邀请家庭成员";
    return;
  }
  clear();
}
async function generate() {
  const issued = await write<Issued>("admin/invitations", {
    expected_active: active.value.map((g) => g.id),
    replace_active: replace.value,
  });
  grantId.value = issued.grant.id;
  expires.value = issued.grant.expires_at;
  link.value = location.origin + "/#invite=" + issued.token;
  panel.value = "邀请家庭成员";
  try {
    qr.value = await QRCode.toDataURL(link.value, {
      width: 320,
      margin: 4,
      color: { dark: "#38251e" },
    });
  } catch {
    error.value = "二维码生成失败，请复制邀请链接";
  }
  active.value = await valid();
  await invites();
}
function invite() {
  run(async () => {
    replace.value = true;
    active.value = await valid();
    if (active.value.length) panel.value = "已有有效邀请";
    else await generate();
  });
}
function cancelGrant(id: string) {
  back.value = !!link.value;
  grantId.value = id;
  panel.value = "撤销这条邀请？";
}
function revoke() {
  run(async () => {
    await write("admin/invitations/" + grantId.value, undefined, "DELETE");
    clear();
    note.value = "已撤销邀请";
    await refresh();
  });
}
function reset() {
  run(async () => {
    const r = await write<Issued>(
      "admin/members/" + target.value!.id + "/password-resets",
    );
    link.value = location.origin + "/#reset=" + r.token;
    expires.value = r.grant.expires_at;
    panel.value = "重置链接已生成";
  });
}
async function copy() {
  try {
    await navigator.clipboard.writeText(link.value);
    copied.value = true;
    error.value = "";
    setTimeout(() => (copied.value = false), 1800);
  } catch {
    error.value = "请选中链接手动复制";
  }
}
async function tick() {
  clock.value = Date.now();
  if (
    !alive ||
    checking ||
    busy.value ||
    document.hidden ||
    panel.value !== "邀请家庭成员"
  )
    return;
  checking = true;
  const id = grantId.value;
  try {
    const latest = await valid();
    if (
      !alive ||
      busy.value ||
      panel.value !== "邀请家庭成员" ||
      grantId.value !== id
    )
      return;
    if (!latest.some((g) => g.id === id)) {
      clear();
      note.value = "邀请已结束，请查看最新记录。";
      await refresh();
      if (history.value.some((g) => g.id === id && g.status === "used"))
        note.value = "邀请已使用，新成员已加入餐桌。";
    }
  } catch {
    if (alive) error.value = "暂时无法刷新邀请状态";
  } finally {
    checking = false;
  }
}
const timer = setInterval(tick, 5000);
onBeforeUnmount(() => {
  alive = false;
  clearInterval(timer);
  clear();
});
onMounted(() => run(refresh));
</script>
<template>
  <div class="acct-content">
    <div class="acct-title">
      <button v-if="admin" class="accent" :disabled="busy" @click="invite">
        <Plus />邀请成员
      </button>
      <h2>家庭成员</h2>
      <p>共同使用这张餐桌的家庭成员。</p>
    </div>
    <p v-if="note" role="status">{{ note }}</p>
    <p v-if="error && !panel" role="alert">
      {{ error
      }}<button :disabled="busy" @click="run(refresh)">重新加载</button>
    </p>
    <h3>
      成员列表 <small>{{ count }}{{ cursor && admin ? "+" : "" }}</small>
    </h3>
    <div class="acct-list">
      <div v-for="m in people" :key="m.id" class="acct-item">
        <Avatar
          :preset="m.avatar_preset"
          :id="m.id"
          :photo="m.avatar?.id ?? m.avatar_id"
        />
        <div>
          <div class="acct-name">
            <strong>{{ m.nickname }}</strong><span
              v-if="m.id === profile.member.id"
              class="acct-badge mine"
              >我</span
            >
            <span
              v-if="admin"
              class="acct-badge"
              :class="{ gold: m.is_admin }"
              >{{ m.is_admin ? "管理员" : "家庭成员" }}</span
            >
          </div>
          <small v-if="m.username">@{{ m.username }}</small>
        </div>
        <button
          v-if="admin && !m.is_admin"
          class="acct-danger"
          :disabled="busy"
          @click="
            target = m;
            panel = '重置成员密码';
            error = '';
          "
        >
          重置密码
        </button>
      </div>
    </div>
    <button v-if="cursor" :disabled="busy" @click="run(() => members(true))">
      更多成员<ChevronDown />
    </button>
    <template v-if="admin">
      <h3>邀请记录</h3>
      <div v-if="records.length" class="acct-list">
        <div v-for="g in records" :key="g.id" class="acct-item">
          <Mail />
          <div>
            <b>邀请 #{{ g.id }}</b
            ><small>{{
              state(g) === "active"
                ? date(g.expires_at) + " 前有效"
                : date(g.created_at) + " 创建"
            }}</small>
          </div>
          <span
            class="acct-badge"
            :class="{
              gold: state(g) === 'active',
              green: state(g) === 'used',
              grey: ['expired', 'revoked'].includes(state(g)),
            }"
            >{{ statuses[state(g)] }}</span
          >
          <button
            v-if="state(g) === 'active'"
            :disabled="busy"
            class="bordered"
            @click="cancelGrant(g.id)"
          >
            撤销
          </button>
        </div>
      </div>
      <p v-else-if="!busy">还没有邀请记录</p>
      <button
        v-if="next"
        class="acct-more"
        :disabled="busy"
        @click="run(() => invites(true))"
      >
        查看更多记录<ChevronDown />
      </button>
    </template>
  </div>
  <AccountDialog v-if="panel" :title="panel" :busy="busy" @close="close">
    <template v-if="panel === '已有有效邀请'">
      <p>还有 {{ active.length }} 条邀请未使用，原链接关闭后无法再次查看。</p>
      <label
        ><input type="checkbox" v-model="replace" />
        同时撤销之前的有效邀请</label
      >
    </template>
    <template v-else-if="panel === '撤销这条邀请？'"
      >撤销后，对应的邀请链接和二维码将立即失效。</template
    >
    <template v-else-if="panel === '重置成员密码' && target">
      <div class="acct-identity">
        <Avatar
          :preset="target.avatar_preset"
          :id="target.id"
          :photo="target.avatar?.id"
        />
        <div>
          <strong>{{ target.nickname }}</strong><small
            >@{{ target.username }}</small
          >
        </div>
      </div>
      <p>请将一次性重置链接私下发送给该成员，由本人设置新密码。</p>
      <small>链接 30 分钟内有效，生成链接不会立即使原密码失效。</small>
    </template>
    <template v-else-if="link">
      <template v-if="expired">链接已过期，请重新生成。</template>
      <template v-else>
        <div v-if="!target" class="acct-invite">
          <Bowls />
          <h3>加入「{{ profile.household.name }}」</h3>
          <img v-if="qr" :src="qr" alt="单次邀请二维码" />
          <p>使用 Table for Two App 扫码</p>
          <div class="acct-or">或</div>
        </div>
        <p v-else>
          <CheckCircle2 /> 仅发送给 {{ target.nickname }}（@{{
            target.username
          }}）
        </p>
        <b>{{ target ? "重置链接" : "邀请链接" }}</b>
        <div class="acct-link">
          <input
            readonly
            :aria-label="target ? '重置链接' : '邀请链接'"
            :value="link"
            @focus="($event.target as HTMLInputElement).select()"
          />
          <button class="bordered" @click="copy">
            <Copy />{{ copied ? "已复制" : "复制" }}
          </button>
        </div>
        <div class="acct-info">
          <Info />
          <div>
            {{
              target ? "30 分钟内" : "24 小时内"
            }}有效，仅可使用一次。<br />截止时间
            {{ date(expires) }}（本机时间）<br />关闭后无法再次查看，请先{{
              target ? "复制。" : "复制或扫码。"
            }}
          </div>
        </div>
        <small v-if="target"
          >重置成功后，该账号的所有设备都需要重新登录。</small
        >
      </template></template
    >
    <p v-if="error" role="alert">{{ error }}</p>
    <template #actions>
      <template v-if="panel === '邀请家庭成员' || panel === '重置链接已生成'">
        <button
          v-if="!target && !expired"
          class="acct-danger"
          @click="cancelGrant(grantId)"
        >
          撤销邀请
        </button>
        <button class="accent" @click="close">完成</button>
      </template>
      <template v-else>
        <button class="bordered" @click="close">取消</button>
        <button
          v-if="panel === '已有有效邀请'"
          class="accent"
          @click="run(generate)"
        >
          生成新邀请
        </button>
        <button
          v-else-if="panel === '重置成员密码'"
          class="accent"
          @click="reset"
        >
          生成重置链接
        </button>
        <button v-else class="accent" @click="revoke">撤销邀请</button>
      </template></template
    >
  </AccountDialog>
</template>
