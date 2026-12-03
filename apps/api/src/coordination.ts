import { Router } from "express";
import { z } from "zod";

type Command = { operation: string; family?: string; target?: string; input?: unknown };
export type CoordinationStore = (token: string, command: Command) => PromiseLike<{
  data: unknown;
  error: { code: string } | null;
}>;

const uuid = z.uuid();
const title = z.string().trim().min(1).max(120);
const instant = z.iso.datetime({ offset: true });
const scope = { family: uuid.optional() };
const target = { target: uuid };
const statusFor: Record<string, number> = {
  P0002: 404, "42501": 403, "23514": 409, "23502": 400, "22023": 400, "22007": 400,
};

export function coordinationRoutes(authenticate: (token: string) => Promise<string | null>, execute: CoordinationStore) {
  const router = Router();

  function register(method: "get" | "post" | "patch" | "delete", path: string, operation: string, schema: z.ZodType) {
    router[method](path, async (req, res) => {
      res.set("Cache-Control", "no-store");
      const token = /^Bearer ([^\s]+)$/i.exec(req.get("authorization") ?? "")?.[1];
      if (!token || !await authenticate(token)) {
        res.status(401).json({ error: { code: "UNAUTHENTICATED" } });
        return;
      }
      const result = schema.safeParse({ ...(method === "get" ? req.query : req.body), ...req.params });
      if (!result.success) {
        res.status(400).json({ error: { code: "INVALID_COORDINATION_REQUEST" } });
        return;
      }
      const { family, target: id, ...input } = result.data as { family?: string; target?: string };
      const { data, error } = await execute(token, { operation, family, target: id, input });
      if (error) {
        const status = statusFor[error.code] ?? 503;
        res.status(status).json({ error: { code: status === 503 ? "SERVICE_UNAVAILABLE" : "COORDINATION_OPERATION_FAILED" } });
        return;
      }
      res.status(operation.endsWith("-create") ? 201 : 200).json({ data });
    });
  }

  register("get", "/coordination", "overview", z.strictObject(scope));
  register("post", "/tasks", "task-create", z.strictObject({
    ...scope, title, dueAt: instant.optional(), assignee: uuid.optional(), cadence: z.enum(["daily", "weekly", "monthly"]).optional(),
  }).refine(input => !input.cadence || !!input.dueAt));
  register("post", "/tasks/:target/complete", "task-complete", z.strictObject({ ...scope, ...target }));
  register("post", "/tasks/:target/assign", "task-assign", z.strictObject({ ...scope, ...target, assignee: uuid.nullable() }));
  register("delete", "/tasks/:target", "task-delete", z.strictObject({ ...scope, ...target }));
  register("post", "/shopping-lists", "list-create", z.strictObject({ family: uuid, title }));
  register("post", "/shopping-lists/:target/archive", "list-archive", z.strictObject({ family: uuid, ...target }));
  register("post", "/shopping-lists/:listId/items", "item-create", z.strictObject({
    family: uuid, listId: uuid, title, quantity: z.string().trim().max(40).optional(),
  }));
  register("patch", "/shopping-lists/:listId/items/:target", "item-purchase", z.strictObject({
    family: uuid, listId: uuid, ...target, purchased: z.boolean(),
  }));
  register("delete", "/shopping-lists/:listId/items/:target", "item-delete", z.strictObject({ family: uuid, listId: uuid, ...target }));
  register("post", "/events", "event-create", z.strictObject({ ...scope, title, startsAt: instant, endsAt: instant.optional() }));
  register("delete", "/events/:target", "event-delete", z.strictObject({ ...scope, ...target }));
  return router;
}
