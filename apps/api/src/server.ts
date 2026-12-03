import { createClient } from "@supabase/supabase-js";
import { z } from "zod";
import { createApp } from "./app.ts";

const env = z.object({
  SUPABASE_URL: z.url(),
  SUPABASE_PUBLISHABLE_KEY: z.string().min(1),
  PORT: z.coerce.number().int().min(1).max(65535).default(4000),
}).parse(process.env);

function supabase(token?: string) {
  return createClient(env.SUPABASE_URL, env.SUPABASE_PUBLISHABLE_KEY, {
    auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false },
    global: { headers: token ? { Authorization: "Bearer " + token } : {} },
  });
}

const identity = supabase();
createApp({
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
