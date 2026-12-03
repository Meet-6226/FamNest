import express from "express";
import { accountRoutes, type AccountStore } from "./account.ts";
import { recordsRoutes, type RecordsStore } from "./records.ts";
import { coordinationRoutes, type CoordinationStore } from "./coordination.ts";
import { familyRoutes, type FamilyStore } from "./families.ts";
import { z } from "zod";
import type { Request } from "express";

const profileUpdate = z.strictObject({
  displayName: z.string().trim().min(1).max(80).optional(),
  timezone: z.string().max(64).refine(value => {
    try {
      new Intl.DateTimeFormat("en", { timeZone: value });
      return true;
    } catch {
      return false;
    }
  }).optional(),
  language: z.literal("en").optional(),
}).refine(value => Object.keys(value).length > 0);

export type ProfileUpdate = z.infer<typeof profileUpdate>;

export interface ProfileStore {
  authenticate(token: string): Promise<string | null>;
  profile(token: string, userId: string, update?: ProfileUpdate): Promise<unknown>;
}

function accessToken(request: Request) {
  return /^Bearer ([^\s]+)$/i.exec(request.get("authorization") ?? "")?.[1];
}

export function createApp(store: ProfileStore & { family?: FamilyStore; coordination?: CoordinationStore; records?: RecordsStore; account?: AccountStore }) {
  const app = express();
  app.disable("x-powered-by");
  app.use(express.json({ limit: "16kb" }));
  app.get("/health", (_request, response) => response.json({ status: "ok" }));
  app.all("/api/v1/profile", async (request, response) => {
    response.set("Cache-Control", "no-store");
    const token = accessToken(request);
    const userId = token && await store.authenticate(token);
    if (!userId) {
      response.status(401).json({ error: { code: "UNAUTHENTICATED" } });
      return;
    }

    if (request.method === "GET" || request.method === "HEAD") {
      response.json({ data: await store.profile(token, userId) });
      return;
    }
    if (request.method !== "PATCH") {
      response.set("Allow", "GET, HEAD, PATCH").status(405).end();
      return;
    }
    const update = profileUpdate.safeParse(request.body);
    if (!update.success) {
      response.status(400).json({ error: { code: "INVALID_PROFILE" } });
      return;
    }
    response.json({ data: await store.profile(token, userId, update.data) });
  });
  if (store.account) app.use("/api/v1", accountRoutes(store.authenticate, store.account));
  if (store.records) app.use("/api/v1", recordsRoutes(store.authenticate, store.records));
  if (store.coordination) app.use("/api/v1", coordinationRoutes(store.authenticate, store.coordination));
  if (store.family) app.use("/api/v1", familyRoutes(store.authenticate, store.family));
  app.use((_request, response) => response.status(404).json({ error: { code: "NOT_FOUND" } }));
  app.use(((error: unknown, _request, response, _next) => {
    const type = error && typeof error === "object" && "type" in error ? error.type : null;
    const status = type === "entity.too.large" ? 413 : type === "entity.parse.failed" ? 400 : 503;
    response.status(status).json({ error: { code: status === 503 ? "SERVICE_UNAVAILABLE" : "INVALID_BODY" } });
  }) satisfies express.ErrorRequestHandler);
  return app;
}
