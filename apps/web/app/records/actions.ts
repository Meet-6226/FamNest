"use server";

import { redirect } from "next/navigation";
import { familyRequest } from "../families/request";
import { recordsHref, type RecordsView } from "../ui/shell";

const views = ["assets", "documents", "health", "reminders"] as const;
const identifier = (value: string) => /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(value) ? value : undefined;

export async function updateRecord(form: FormData) {
  const field = (name: string) => String(form.get(name) ?? "").trim();
  const view = views.includes(field("view") as RecordsView) ? field("view") as RecordsView : "documents";
  const family = identifier(field("family"));
  const id = identifier(field("id"));
  const action = field("action");
  const route = recordsHref(view, family);
  const detail = id ? "&id=" + id : "";
  const fail = (reason = "failed") => redirect(route + detail + "&notice=" + reason);
  const values = (...keys: string[]) => Object.fromEntries(keys.flatMap(key => field(key) ? [[key, field(key)]] : []));
  const vault = values("title", "category", "notes", "occurrenceOn", "dueOn");
  const asset = { workspace: family, ...values("name", "category", "model", "purchasedOn", "warrantyUntil", "maintenanceOn") };
  const grant = { family: field("grantFamily"), recipient: field("recipient") };
  let response: Response | null;
  switch (action) {
    case "asset-create": response = await familyRequest("/assets", "POST", asset); break;
    case "asset-update": response = await familyRequest("/assets/" + id, "PATCH", asset); break;
    case "asset-delete": response = await familyRequest("/assets/" + id, "DELETE", { workspace: family }); break;
    case "asset-service": response = await familyRequest("/assets/" + id + "/service", "POST", {
      workspace: family, ...values("notes", "servicedOn"),
    }); break;
    case "vault-create":
      response = await familyRequest("/vault", "POST", {
        ...vault, kind: view === "documents" ? "document" : field("kind") === "appointment" ? "appointment" : "health",
      });
      break;
    case "vault-update": response = await familyRequest("/vault/" + id, "PATCH", vault); break;
    case "vault-delete": response = await familyRequest("/vault/" + id, "DELETE", {}); break;
    case "grant": response = await familyRequest("/vault/" + id + "/grants", "POST", grant); break;
    case "revoke": response = await familyRequest("/vault/" + id + "/grants", "DELETE", grant); break;
    case "read": response = await familyRequest("/reminders/" + id + "/read", "POST", {}); break;
    case "read-all": response = await familyRequest("/reminders/read-all", "POST", {}); break;
    case "preferences": response = await familyRequest("/reminders/preferences", "PATCH", { pushEnabled: field("enabled") === "on" }); break;
    case "file-upload": {
      const file = form.get("file");
      if (!id || !(file instanceof File) || !file.size || file.size > 5_000_000) return fail("file-size");
      response = await familyRequest("/private-files/" + (view === "assets" ? "asset/" : "record/") + id + "/upload",
        "POST", await file.arrayBuffer());
      if (response?.status === 415) return fail("file-type");
      if (response?.status === 409) return fail("file-conflict");
      break;
    }
    case "file-download": {
      response = await familyRequest("/private-files/" + (view === "assets" ? "asset/" : "record/") + id + "/download", "POST");
      if (!response?.ok) return fail("file-unavailable");
      const { data } = await response.json();
      const url = new URL(data.url);
      if (url.protocol !== "https:" || url.origin !== new URL(process.env.SUPABASE_URL!).origin) return fail("file-unavailable");
      redirect(url.href);
    }
    default: return fail();
  }
  if (!response?.ok) return fail();
  if (action.endsWith("-create")) {
    const { data } = await response.json();
    redirect(route + "&id=" + encodeURIComponent(data.id));
  }
  redirect(route + (action.endsWith("-delete") || view === "reminders" ? "" : detail));
}
