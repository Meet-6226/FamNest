import { createClient } from "@supabase/supabase-js";
import { authClient, publishableKey, supabaseUrl } from "../../../lib/auth";

export const dynamic = "force-dynamic";

export async function GET(request: Request) {
  const family = new URL(request.url).searchParams.get("family");
  if (!family || !/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(family)) {
    return new Response(null, { status: 400 });
  }
  const auth = await authClient();
  const { data: { session } } = await auth.auth.getSession();
  if (!session) return new Response(null, { status: 401 });
  const client = createClient(supabaseUrl, publishableKey, {
    accessToken: async () => session.access_token,
  });
  const { data, error } = await client.rpc("can_subscribe_workspace", { scope: family });
  if (error || data !== true) return new Response(null, { status: 404 });

  const encoder = new TextEncoder();
  const channel = client.channel("workspace:" + family);
  let shutdown = (_finish: boolean) => {};
  const body = new ReadableStream<Uint8Array>({
    start(controller) {
      let closed = false;
      const send = (message: string) => {
        if (!closed) controller.enqueue(encoder.encode(message));
      };
      const close = () => shutdown(true);
      const timeout = setTimeout(close, 25_000);
      shutdown = finish => {
        if (closed) return;
        closed = true;
        clearTimeout(timeout);
        request.signal.removeEventListener("abort", close);
        void client.removeChannel(channel);
        if (finish) controller.close();
      };
      if (request.signal.aborted) {
        close();
        return;
      }
      request.signal.addEventListener("abort", close, { once: true });
      send("retry: 5000\n\n");
      channel.on("postgres_changes", {
        event: "*", schema: "public", table: "workspace_signals", filter: "family_id=eq." + family,
      }, () => send("event: workspace\ndata: refresh\n\n")).subscribe(status => {
        if (status === "SUBSCRIBED") send("event: workspace\ndata: refresh\n\n");
        if (status === "CHANNEL_ERROR" || status === "TIMED_OUT") close();
      });
    },
    cancel() { shutdown(false); },
  });

  return new Response(body, { headers: {
    "Content-Type": "text/event-stream",
    "Cache-Control": "private, no-cache, no-transform",
    "X-Accel-Buffering": "no",
  }});
}
