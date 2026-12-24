export interface Profile {
  member: {
    id: string;
    username: string;
    nickname: string;
    is_admin: boolean;
    rev: number;
    avatar: { id: string } | null;
  };
  household: {
    rev: number;
    name: string;
    instance_key: string;
    timezone: string;
    server_url: string;
  };
  csrf_token: string;
}
export interface Auth {
  self: Profile;
}
export interface Issued {
  token: string;
  grant: { id: string; expires_at: string };
}
export interface Invitation {
  household_name: string;
  expires_at: string;
}
export class ApiError extends Error {
  constructor(
    readonly status: number,
    message: string,
    readonly code?: string,
  ) {
    super(message);
  }
}
export const expired = new EventTarget();
let epoch = 0;
let instanceKey: string | undefined;
export function changeSession(key?: string) {
  instanceKey = key;
  epoch++;
}
export async function checkInstance() {
  const started = epoch;
  const probe = await fetch("/api/v1/instance", {
    credentials: "omit",
    redirect: "error",
    cache: "no-store",
    signal: AbortSignal.timeout(15000),
  }).catch(() => null);
  if (!probe?.ok) throw new Error("无法确认餐桌，请检查连接后重试");
  const info = await probe.json();
  if (started !== epoch || !instanceKey || info.instance_key !== instanceKey) {
    if (started === epoch) expired.dispatchEvent(new Event("expired"));
    throw new Error("餐桌已更换，请重新登录");
  }
}
export async function request<T>(
  path: string,
  method = "GET",
  body?: object,
  csrf?: string,
): Promise<T> {
  const started = epoch;
  // A self-hosted URL may have been repointed while an editor was open.
  if (csrf) await checkInstance();
  const headers = new Headers();
  if (body && !(body instanceof FormData))
    headers.set("Content-Type", "application/json");
  if (csrf) headers.set("X-CSRF-Token", csrf);
  let response;
  try {
    response = await fetch("/api/v1/" + path, {
      method,
      credentials: "same-origin",
      redirect: "error",
      cache: "no-store",
      headers,
      body: body instanceof FormData ? body : JSON.stringify(body),
      signal: AbortSignal.timeout(body instanceof FormData ? 60000 : 15000),
    });
  } catch {
    throw new Error("网络连接中断，请检查网络后刷新确认结果。");
  }
  if (response.status === 204) return undefined as T;
  const data = await response.json().catch(() => null);
  if (
    response.status === 401 &&
    data?.code === "session_expired" &&
    started === epoch
  )
    expired.dispatchEvent(new Event("expired"));
  if (!response.ok)
    throw new ApiError(
      response.status,
      data?.message ?? "服务器暂时不可用",
      data?.code,
    );
  if (!data) throw new Error("服务器响应异常");
  return data as T;
}
