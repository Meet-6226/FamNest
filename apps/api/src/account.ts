import { Router } from "express";
import { z } from "zod";

export interface AccountStore {
  export(token: string): Promise<unknown>;
  delete(user: string, token: string): Promise<"deleted" | "reauthenticate" | "owns-family" | "unavailable">;
}

const authentication = z.object({
  amr: z.array(z.object({ method: z.string(), timestamp: z.number() })).optional(),
});
const freshMethods = new Set(["password", "oauth", "otp", "magiclink", "sso/saml", "totp"]);

export function recentlyAuthenticated(token: string, now = Math.floor(Date.now() / 1000)) {
  try {
    const payload = token.split(".")[1];
    const claims = authentication.safeParse(JSON.parse(Buffer.from(payload, "base64url").toString("utf8")));
    return claims.success && (claims.data.amr ?? []).some(({ method, timestamp }) =>
      freshMethods.has(method) && timestamp >= now - 300 && timestamp <= now + 15);
  } catch {
    return false;
  }
}

export function accountRoutes(authenticate: (token: string) => Promise<string | null>, store: AccountStore) {
  const router = Router();
  router.all(["/profile/export", "/profile/account"], async (req, res, next) => {
    res.set("Cache-Control", "private, no-store");
    const token = /^Bearer ([^\s]+)$/i.exec(req.get("authorization") ?? "")?.[1];
    const actor = token && await authenticate(token);
    if (!token || !actor) {
      res.status(401).json({ error: { code: "UNAUTHENTICATED" } });
      return;
    }
    if (req.path === "/profile/export" && req.method === "GET") {
      res.attachment("famnest-personal-data.json").json(await store.export(token));
      return;
    }
    if (req.path === "/profile/account" && req.method === "DELETE") {
      if (req.body?.confirmation !== "DELETE MY ACCOUNT") {
        res.status(400).json({ error: { code: "CONFIRMATION_REQUIRED" } });
        return;
      }
      const outcome = await store.delete(actor, token);
      if (outcome === "deleted") res.sendStatus(204);
      else if (outcome === "reauthenticate") res.status(403).json({ error: { code: "RECENT_SIGN_IN_REQUIRED" } });
      else if (outcome === "owns-family") res.status(409).json({ error: { code: "TRANSFER_WORKSPACE_OWNERSHIP" } });
      else res.status(503).json({ error: { code: "ACCOUNT_DELETION_UNAVAILABLE" } });
      return;
    }
    next();
  });
  return router;
}
