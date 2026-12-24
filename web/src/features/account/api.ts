export interface Profile {
  member: { id: string; username: string; nickname: string; is_admin: boolean };
  household: {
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
  grant: { expires_at: string };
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
export async function request<T>(
  path: string,
  method = "GET",
  body?: object,
  csrf?: string,
): Promise<T> {
  const headers = new Headers();
  if (body) headers.set("Content-Type", "application/json");
  if (csrf) headers.set("X-CSRF-Token", csrf);
  let response;
  try {
    response = await fetch("/api/v1/" + path, {
      method,
      credentials: "same-origin",
      redirect: "error",
      cache: "no-store",
      headers,
      body: JSON.stringify(body),
      signal: AbortSignal.timeout(15000),
    });
  } catch {
    throw new Error("网络连接中断，请检查网络后刷新确认结果。");
  }
  if (response.status === 204) return undefined as T;
  const data = await response.json().catch(() => null);
  if (!response.ok)
    throw new ApiError(
      response.status,
      data?.message ?? "服务器暂时不可用",
      data?.code,
    );
  if (!data) throw new Error("服务器响应异常");
  return data as T;
}
