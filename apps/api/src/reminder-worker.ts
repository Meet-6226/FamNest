import { timingSafeEqual } from "node:crypto";
import type { SupabaseClient } from "@supabase/supabase-js";
import type { Messaging } from "firebase-admin/messaging";

type Job = { id: string; lease: string; notice_id: string; token: string };
const invalidTokens = new Set(["messaging/invalid-registration-token", "messaging/registration-token-not-registered"]);

export function reminderWorker(admin: SupabaseClient, secret: string, messaging?: Messaging) {
  const expected = Buffer.from(secret);
  return async (provided: string) => {
    const received = Buffer.from(provided);
    if (expected.length !== received.length || !timingSafeEqual(expected, received)) return false;

    const cleanup = await admin.rpc("private_file_cleanup");
    if (cleanup.error) throw cleanup.error;
    const files = cleanup.data as string[];
    if (files.length) {
      const removed = await admin.storage.from("famnest-private").remove(files);
      if (removed.error) throw removed.error;
      const cleared = await admin.rpc("private_file_cleanup", { removed: files });
      if (cleared.error) throw cleared.error;
    }
    if (!messaging) return true;

    const claim = await admin.rpc("claim_reminder_push");
    if (claim.error) throw claim.error;
    await Promise.all((claim.data as Job[]).map(async job => {
      let outcome = "sent";
      try {
        await messaging.send({
          token: job.token,
          notification: { title: "FamNest", body: "You have a new reminder." },
          data: { reminderId: job.notice_id },
        });
      } catch (error) {
        const code = error && typeof error === "object" && "code" in error ? String(error.code) : "";
        outcome = invalidTokens.has(code) ? "invalid-token" : "retry";
      }
      const result = await admin.rpc("finish_reminder_push", { job: job.id, claim: job.lease, outcome });
      if (result.error) throw result.error;
    }));
    return true;
  };
}
