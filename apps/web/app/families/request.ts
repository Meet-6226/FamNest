import { authClient } from "../../lib/auth";

export async function familyRequest(path: string, method = "GET", body?: Record<string, unknown> | ArrayBuffer) {
  const origin = process.env.API_URL;
  if (!origin) return null;
  const { data } = await (await authClient(method !== "GET")).auth.getSession();
  if (!data.session) return null;
  const binary = body instanceof ArrayBuffer;
  return fetch(new URL("/api/v1" + path, origin), {
    method,
    headers: { Authorization: "Bearer " + data.session.access_token, "Content-Type": binary ? "application/octet-stream" : "application/json" },
    body: binary ? body : body ? JSON.stringify(body) : undefined,
    cache: "no-store",
  }).catch(() => null);
}
