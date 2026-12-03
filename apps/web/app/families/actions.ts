"use server";

import { redirect } from "next/navigation";
import { refresh } from "next/cache";
import { familyRequest } from "./request";

function formId(value: FormDataEntryValue | null) {
  return typeof value === "string" && /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(value) ? value : "";
}

export async function changeFamily(form: FormData) {
  const operation = form.get("operation");
  const family = formId(form.get("family"));
  const target = formId(form.get("target"));
  const base = "/families/" + family;
  const selection = family ? "?family=" + family : "";
  const value = String(form.get("value") ?? "");
  let response: Response | null;
  switch (operation) {
    case "create": response = await familyRequest("/families", "POST", { name: value }); break;
    case "accept": response = await familyRequest("/invitations/accept", "POST", { token: value.trim() }); break;
    case "reject": response = await familyRequest("/invitations/reject", "POST", { token: value.trim() }); break;
    case "rename": response = await familyRequest(base, "PATCH", { name: value }); break;
    case "role": response = await familyRequest(base + "/members/" + target, "PATCH", { role: value }); break;
    case "remove": response = await familyRequest(base + "/members/" + target, "DELETE"); break;
    case "transfer": response = await familyRequest(base + "/transfer/" + target, "POST"); break;
    case "cancel": response = await familyRequest(base + "/invitations/" + target, "DELETE"); break;
    case "delete": response = await familyRequest(base, "DELETE", { confirmation: value }); break;
    default: return;
  }

  if (!response?.ok) redirect("/families" + selection + (selection ? "&" : "?") + "failed=1");
  if (operation === "create" || operation === "accept") {
    const { data } = await response.json();
    redirect("/families?family=" + encodeURIComponent(data.id));
  }
  redirect("/families" + selection);
}

export async function inviteMember(_previous: { token?: string; error?: string }, form: FormData): Promise<{ token?: string; error?: string }> {
  const family = formId(form.get("family"));
  const email = String(form.get("email") ?? "");
  const response = await familyRequest("/families/" + family + "/invitations", "POST", { email });
  if (!response?.ok) return { error: "Could not create the invitation." };
  const { data } = await response.json();
  refresh();
  return { token: data.token as string };
}
