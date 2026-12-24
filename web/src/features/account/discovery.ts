export const states = {
  checking: ["正在连接餐桌", "正在检查服务器和应用版本…"],
  empty: [
    "等待创建餐桌",
    "服务器已连接，还没有家庭。下一步是设置餐桌名称和首个账号。",
  ],
  ready: ["欢迎回来", "已找到家庭餐桌，可以进入登录流程。"],
  incompatible: ["版本不兼容", "请更新应用或联系管理员检查服务端版本。"],
  timeout: ["连接超时", "服务器没有及时响应，请检查网络后重试。"],
  failed: ["无法连接餐桌", "请检查服务地址和网络连接，然后重试。"],
} as const;

export type Status = keyof typeof states;
export function classify(data: unknown): Status {
  if (
    !data ||
    typeof data !== "object" ||
    !("api_majors" in data) ||
    !Array.isArray(data.api_majors) ||
    !data.api_majors.every(Number.isInteger)
  )
    return "failed";
  if (!data.api_majors.includes(1)) return "incompatible";
  if (!("initialized" in data && "instance_key" in data)) return "failed";
  if (data.initialized === false && data.instance_key === null) return "empty";
  if (
    data.initialized === true &&
    typeof data.instance_key === "string" &&
    data.instance_key.trim()
  )
    return "ready";
  return "failed";
}
export async function discover(timeoutMs = 15000): Promise<Status> {
  const signal = AbortSignal.timeout(timeoutMs);
  try {
    const response = await fetch("/api/v1/instance", {
      signal,
      credentials: "omit",
      cache: "no-store",
      redirect: "error",
    });
    if (response.status !== 200) return "failed";
    return classify(await response.json());
  } catch {
    return signal.aborted ? "timeout" : "failed";
  }
}
