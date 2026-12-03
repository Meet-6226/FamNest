import { recentlyAuthenticated } from "./account.ts";
import { createClient } from "@supabase/supabase-js";
import { z } from "zod";
import { applicationDefault, initializeApp } from "firebase-admin/app";
import { getMessaging } from "firebase-admin/messaging";
import { reminderWorker } from "./reminder-worker.ts";
import { createApp } from "./app.ts";

const env = z.object({
  SUPABASE_URL: z.url(),
  SUPABASE_PUBLISHABLE_KEY: z.string().min(1),
  SUPABASE_SECRET_KEY: z.string().min(1).optional(),
  REMINDER_WORKER_SECRET: z.string().min(32).optional(),
  FAMNEST_FCM_ENABLED: z.enum(["true", "false"]).optional(),
  PORT: z.coerce.number().int().min(1).max(65535).default(4000),
}).parse(process.env);

function supabase(token?: string) {
  return createClient(env.SUPABASE_URL, env.SUPABASE_PUBLISHABLE_KEY, {
    auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false },
    global: { headers: token ? { Authorization: "Bearer " + token } : {} },
  });
}

const identity = supabase();
const admin = env.SUPABASE_SECRET_KEY && createClient(env.SUPABASE_URL, env.SUPABASE_SECRET_KEY, {
  auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false },
});
const fcm = env.FAMNEST_FCM_ENABLED === "true"
  ? getMessaging(initializeApp({ credential: applicationDefault() }))
  : undefined;
const worker = admin && env.REMINDER_WORKER_SECRET
  ? reminderWorker(admin, env.REMINDER_WORKER_SECRET, fcm)
  : undefined;

createApp({
  account: {
    async export(token) {
      const { data, error } = await supabase(token).rpc("account_export");
      if (error) throw error;
      return data;
    },
    async delete(actor, token) {
      if (!admin) return "unavailable";
      if (!recentlyAuthenticated(token)) return "reauthenticate";
      const memberships = await supabase(token).rpc("family_command", { operation: "list" });
      if (memberships.error) return "unavailable";
      if ((memberships.data as { role: string }[]).some(member => member.role === "owner")) return "owns-family";
      const { error } = await admin.auth.admin.deleteUser(actor, false);
      return error ? "unavailable" : "deleted";
    },
  },
  records: {
    command: (token, name, parameters) => supabase(token).rpc(name, parameters),
    storageEnabled: !!admin,
    async uploadFile(id, bytes, type) {
      if (!admin) return false;
      const { error } = await admin.storage.from("famnest-private").upload(id, bytes, { contentType: type, upsert: false });
      return !error;
    },
    async downloadFile(id) {
      if (!admin) return null;
      const { data } = await admin.storage.from("famnest-private").createSignedUrl(id, 60, { download: "FamNest-attachment" });
      return data?.signedUrl ?? null;
    },
    runWorker: worker,
  },
  async authenticate(token) {
    const { data, error } = await identity.auth.getUser(token);
    if (error && ![400, 401, 403, 422].includes(error.status ?? 0)) throw error;
    return data.user?.id ?? null;
  },
  async coordination(token, params) {
    return supabase(token).rpc("coordination_command", params);
  },
  async family(token, params) {
    return supabase(token).rpc("family_command", params);
  },
  async profile(token, userId, update) {
    const table = supabase(token).from("profiles");
    const query = update
      ? table.update({ display_name: update.displayName, timezone: update.timezone, language: update.language })
      : table;
    const { data, error } = await query.select("id, display_name, timezone, language").eq("id", userId).single();
    if (error) throw error;
    return { id: data.id, displayName: data.display_name, timezone: data.timezone, language: data.language };
  },
}).listen(env.PORT, () => console.log("FamNest API listening on port " + env.PORT));
