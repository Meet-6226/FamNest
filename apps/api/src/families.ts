import { Router } from "express";
import { z } from "zod";

type Command = { operation: string; family?: string; target?: string; value?: string };
export type FamilyStore = (token: string, command: Command) => PromiseLike<{
  data: unknown;
  error: { code: string } | null;
}>;

export function familyRoutes(authenticate: (token: string) => Promise<string | null>, execute: FamilyStore) {
  const router = Router();
  const uuid = z.uuid();
  const name = z.string().trim().min(1).max(80);
  const tokenValue = z.string().regex(/^[a-f0-9]{64}$/);
  const statusByCode: Record<string, number> = { P0002: 404, "42501": 403, "23514": 409, "22023": 400 };

  function register(method: "get" | "post" | "patch" | "delete", path: string, operation: string,
    field?: { name: string; schema: z.ZodType<string> }) {
    router[method](path, async (req, res) => {
      res.set("Cache-Control", "no-store");
      const token = /^Bearer ([^\s]+)$/i.exec(req.get("authorization") ?? "")?.[1];
      if (!token || !await authenticate(token)) {
        res.status(401).json({ error: { code: "UNAUTHENTICATED" } });
        return;
      }
      const params = z.strictObject({ family: uuid.optional(), target: uuid.optional() }).safeParse(req.params);
      const payload = field ? field.schema.safeParse(req.body?.[field.name]) : null;
      if (!params.success || payload?.success === false) {
        res.status(400).json({ error: { code: "INVALID_FAMILY_REQUEST" } });
        return;
      }
      const { data, error } = await execute(token, { operation, ...params.data, value: payload?.data });
      if (error) {
        const status = statusByCode[error.code] ?? 503;
        res.status(status).json({ error: { code: status === 503 ? "SERVICE_UNAVAILABLE" : "FAMILY_OPERATION_FAILED" } });
        return;
      }
      res.status(operation === "create" || operation === "invite" ? 201 : 200).json({ data });
    });
  }

  register("get", "/families", "list");
  register("post", "/families", "create", { name: "name", schema: name });
  register("patch", "/families/:family", "rename", { name: "name", schema: name });
  register("delete", "/families/:family", "delete", { name: "confirmation", schema: z.literal("DELETE") });
  register("get", "/families/:family/members", "members");
  register("patch", "/families/:family/members/:target", "role", { name: "role", schema: z.enum(["admin", "member"]) });
  register("delete", "/families/:family/members/:target", "remove");
  register("post", "/families/:family/transfer/:target", "transfer");
  register("get", "/families/:family/invitations", "invitations");
  register("post", "/families/:family/invitations", "invite", { name: "email", schema: z.email().max(254) });
  register("delete", "/families/:family/invitations/:target", "cancel");
  register("post", "/invitations/accept", "accept", { name: "token", schema: tokenValue });
  register("post", "/invitations/reject", "reject", { name: "token", schema: tokenValue });
  return router;
}
