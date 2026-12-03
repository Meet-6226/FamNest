"use server";

import { redirect } from "next/navigation";
import { authClient } from "../lib/auth";

export async function authenticate(form: FormData) {
  const client = await authClient();
  const mode = form.get("mode");
  const email = String(form.get("email") ?? "").trim();
  const password = String(form.get("password") ?? "");
  const callback = new URL("/auth/callback", process.env.APP_ORIGIN);
  if (mode === "google") {
    const { data } = await client.auth.signInWithOAuth({ provider: "google", options: { redirectTo: callback.href } });
    redirect(data.url ?? "/?notice=failed");
  }
  if (mode === "register") {
    const { error } = await client.auth.signUp({ email, password, options: { emailRedirectTo: callback.href } });
    redirect(error ? "/?notice=failed" : "/?notice=verify");
  }
  if (mode === "forgot") {
    callback.searchParams.set("mode", "reset");
    await client.auth.resetPasswordForEmail(email, { redirectTo: callback.href });
    redirect("/?notice=recovery");
  }
  if (mode === "reset") {
    const { error } = await client.auth.updateUser({ password });
    redirect(error ? "/?mode=reset&notice=failed" : "/?notice=updated");
  }
  const { error } = await client.auth.signInWithPassword({ email, password });
  redirect(error ? "/?notice=failed" : "/workspace");
}

export async function logout() {
  const { error } = await (await authClient()).auth.signOut({ scope: "local" });
  redirect(error ? "/?notice=failed" : "/");
}

export async function updateProfile(form: FormData) {
  const { data } = await (await authClient()).auth.getSession();
  if (!data.session) redirect("/");
  const response = await fetch(new URL("/api/v1/profile", process.env.API_URL), {
    method: "PATCH",
    headers: { Authorization: "Bearer " + data.session.access_token, "Content-Type": "application/json" },
    body: JSON.stringify({ displayName: form.get("displayName"), timezone: form.get("timezone") }),
    cache: "no-store",
  }).catch(() => null);
  redirect(response?.ok ? "/?notice=saved" : "/?notice=failed");
}

export async function deleteAccount(form: FormData) {
  const client = await authClient();
  const { data } = await client.auth.getSession();
  if (!data.session) redirect("/");
  const response = await fetch(new URL("/api/v1/profile/account", process.env.API_URL), {
    method: "DELETE",
    headers: { Authorization: "Bearer " + data.session.access_token, "Content-Type": "application/json" },
    body: JSON.stringify({ confirmation: form.get("confirmation") }),
    cache: "no-store",
  }).catch(() => null);
  if (response?.status === 403) redirect("/?notice=sign-in-again");
  if (response?.status === 409) redirect("/?notice=transfer-first");
  if (!response?.ok) redirect("/?notice=delete-unavailable");
  await client.auth.signOut({ scope: "local" });
  redirect("/?notice=deleted");
}
