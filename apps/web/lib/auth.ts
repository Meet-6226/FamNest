import { createServerClient } from "@supabase/ssr";
import { cookies } from "next/headers";

export const supabaseUrl = process.env.SUPABASE_URL!;
export const publishableKey = process.env.SUPABASE_PUBLISHABLE_KEY!;

export async function authClient(writable = true) {
  const jar = await cookies();
  return createServerClient(supabaseUrl, publishableKey, {
    cookieOptions: { httpOnly: true, sameSite: "lax", secure: process.env.APP_ORIGIN?.startsWith("https:") ?? true },
    cookies: {
      getAll: () => jar.getAll(),
      setAll: (items) => {
        if (!writable) return;
        for (const { name, value, options } of items) jar.set(name, value, options);
      },
    },
  });
}
