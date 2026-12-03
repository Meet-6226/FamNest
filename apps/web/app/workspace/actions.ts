"use server";

import { redirect } from "next/navigation";
import { familyRequest } from "../families/request";

function identifier(value: string) {
  return /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(value) ? value : undefined;
}

export async function updateWorkspace(form: FormData) {
  const field = (name: string) => String(form.get(name) ?? "").trim();
  const family = identifier(field("family"));
  const target = identifier(field("target"));
  const list = identifier(field("list"));
  const title = field("title");
  const timestamp = (name: string) => {
    const value = field(name);
    return value.length === 16 ? value + ":00Z" : value + "Z";
  };
  const params = new URLSearchParams();
  if (family) params.set("family", family);
  const view = field("view");
  if (["tasks", "shopping", "calendar"].includes(view)) params.set("view", view);
  if (view === "shopping" && list) params.set("list", list);
  const route = "/workspace" + (params.size ? "?" + params.toString() : "");
  const failed = route + (params.size ? "&" : "?") + "failed=1";
  if ((field("family") && !family) || (field("target") && !target) || (field("list") && !list)) redirect(failed);
  const body = family ? { family } : {};
  let response: Response | null;
  switch (field("action")) {
    case "task":
      response = await familyRequest("/tasks", "POST", {
        ...body, title,
        ...(field("time") ? { dueAt: timestamp("time") } : {}),
        ...(field("assignee") ? { assignee: field("assignee") } : {}),
        ...(field("cadence") ? { cadence: field("cadence") } : {}),
      });
      break;
    case "complete": response = await familyRequest("/tasks/" + target + "/complete", "POST", body); break;
    case "delete-task": response = await familyRequest("/tasks/" + target, "DELETE", body); break;
    case "assign": response = await familyRequest("/tasks/" + target + "/assign", "POST", {
      ...body, assignee: field("assignee") || null,
    }); break;
    case "list": response = await familyRequest("/shopping-lists", "POST", { ...body, title }); break;
    case "archive": response = await familyRequest("/shopping-lists/" + target + "/archive", "POST", body); break;
    case "item": response = await familyRequest("/shopping-lists/" + list + "/items", "POST", {
      ...body, title, quantity: field("quantity"),
    }); break;
    case "purchase": response = await familyRequest("/shopping-lists/" + list + "/items/" + target, "PATCH", {
      ...body, purchased: field("purchased") === "true",
    }); break;
    case "remove-item": response = await familyRequest("/shopping-lists/" + list + "/items/" + target, "DELETE", body); break;
    case "event": response = await familyRequest("/events", "POST", {
      ...body, title, startsAt: timestamp("time"), ...(field("end") ? { endsAt: timestamp("end") } : {}),
    }); break;
    case "remove-event": response = await familyRequest("/events/" + target, "DELETE", body); break;
    default: redirect(failed);
  }
  redirect(response?.ok ? route : failed);
}
