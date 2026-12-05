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
  const action = field("action");
  const isCreation = action === "task" || action === "event" || action === "list";
  const retryCreation = (reason: string): never => {
    params.set("add", "1");
    params.set("failed", reason);
    redirect("/workspace?" + params.toString() + "#workspace-create");
  };
  if (action === "task" && field("cadence") && !field("time")) retryCreation("task-date");
  if (action === "event" && field("end") && Date.parse(timestamp("end")) < Date.parse(timestamp("time"))) {
    retryCreation("event-range");
  }
  let response: Response | null;
  switch (action) {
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
  if (isCreation) {
    if (!response?.ok) retryCreation(!response || response.status >= 500 ? "unavailable"
      : [401, 403, 404].includes(response.status) ? "access" : "invalid");
    if (action === "list") {
      const { data } = await response!.json();
      const createdList = identifier(data.id);
      if (createdList) params.set("list", createdList);
    }
    if (action === "event") {
      const starts = new Date(timestamp("time"));
      const today = new Date();
      const offset = (starts.getUTCFullYear() - today.getUTCFullYear()) * 12 + starts.getUTCMonth() - today.getUTCMonth();
      if (offset === 1 || offset === 2) params.set("month", String(offset));
    }
    params.set("created", action);
    redirect("/workspace?" + params.toString());
  }
  redirect(response?.ok ? route : failed);
}
