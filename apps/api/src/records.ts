import express, { Router, type Request } from "express";
import { PDFDocument } from "pdf-lib";
import sharp from "sharp";
import { z } from "zod";

type Target = "asset_command" | "vault_command" | "reminder_command" | "private_file_command";
type Parameters = Record<string, unknown>;
type Result = { data: unknown; error: { code: string } | null };
export interface RecordsStore {
  command(token: string, name: Target, parameters: Parameters): PromiseLike<Result>;
  uploadFile(id: string, bytes: Buffer, type: string): Promise<boolean>;
  downloadFile(id: string): Promise<string | null>;
  storageEnabled: boolean;
  runWorker?(secret: string): Promise<boolean>;
}

const id = z.uuid();
const title = z.string().trim().min(1).max(120);
const date = z.iso.date().optional();
const category = z.string().trim().max(60).optional();
const kind = z.enum(["document", "health", "appointment"]);
const asset = z.strictObject({
  workspace: id, name: title, category, model: z.string().trim().max(120).optional(),
  purchasedOn: date, warrantyUntil: date, maintenanceOn: date,
});
const vault = z.strictObject({
  title, category, notes: z.string().trim().max(2000).optional(), occurrenceOn: date, dueOn: date,
});

async function validateFile(bytes: Buffer) {
  try {
    if (bytes.subarray(0, 5).toString() === "%PDF-") {
      const pdf = await PDFDocument.load(bytes, { throwOnInvalidObject: true, updateMetadata: false });
      if (pdf.getPageCount() === 0 || pdf.getPageCount() > 100) return null;
      return { bytes, type: "application/pdf" };
    }
    const image = sharp(bytes, { limitInputPixels: 16_000_000, failOn: "error" });
    const { format } = await image.metadata();
    if (format !== "jpeg" && format !== "png") return null;
    const rebuilt = await image.rotate().toFormat(format).toBuffer();
    if (rebuilt.length > 5_000_000) return null;
    return { bytes: rebuilt, type: format === "png" ? "image/png" : "image/jpeg" };
  } catch {
    return null;
  }
}

const statusMap: Record<string, number> = {
  P0002: 404, "42501": 403, "23514": 409, "23505": 409, "23502": 400, "22023": 400, "22007": 400, "22008": 400,
};

export function recordsRoutes(authenticate: (token: string) => Promise<string | null>, store: RecordsStore) {
  const router = Router();
  const raw = express.raw({ type: "application/octet-stream", limit: 5_000_000 });
  const bearer = (req: Request) => /^Bearer ([^\s]+)$/i.exec(req.get("authorization") ?? "")?.[1];

  function register(method: "get" | "post" | "patch" | "delete", path: string, command: Target, operation: string, schema: z.ZodType) {
    router[method](path, async (req, res) => {
      res.set("Cache-Control", "no-store");
      const token = bearer(req);
      if (!token || !await authenticate(token)) {
        res.status(401).json({ error: { code: "UNAUTHENTICATED" } });
        return;
      }
      const parsed = schema.safeParse({ ...(method === "get" ? req.query : req.body), ...req.params });
      if (!parsed.success) {
        res.status(400).json({ error: { code: "INVALID_RECORD_REQUEST" } });
        return;
      }
      const { workspace, target, ...input } = parsed.data as Parameters;
      const { data, error } = await store.command(token, command, { operation, workspace, target, input });
      if (error) {
        res.status(statusMap[error.code] ?? 503).json({ error: { code: "RECORD_REQUEST_FAILED" } });
        return;
      }
      res.status(operation === "create" ? 201 : 200).json({ data });
    });
  }

  register("get", "/assets", "asset_command", "list", z.strictObject({ workspace: id }));
  register("post", "/assets", "asset_command", "create", asset);
  register("patch", "/assets/:target", "asset_command", "update", asset.extend({ target: id }));
  register("delete", "/assets/:target", "asset_command", "delete", z.strictObject({ workspace: id, target: id }));
  register("post", "/assets/:target/service", "asset_command", "service", z.strictObject({
    workspace: id, target: id, servicedOn: z.iso.date(), notes: z.string().trim().min(1).max(1000),
  }));
  register("get", "/vault", "vault_command", "list", z.strictObject({ kind, query: z.string().trim().max(120).optional() }));
  register("post", "/vault", "vault_command", "create", vault.extend({ kind }));
  register("patch", "/vault/:target", "vault_command", "update", vault.extend({ target: id }));
  register("delete", "/vault/:target", "vault_command", "delete", z.strictObject({ target: id }));
  const share = z.strictObject({ family: id, recipient: id, target: id });
  register("post", "/vault/:target/grants", "vault_command", "share", share);
  register("delete", "/vault/:target/grants", "vault_command", "revoke", share);
  register("get", "/reminders", "reminder_command", "list", z.strictObject({}));
  register("get", "/reminders/agenda", "reminder_command", "agenda", z.strictObject({ target: id.optional() }));
  register("post", "/reminders/read-all", "reminder_command", "read-all", z.strictObject({}));
  register("post", "/reminders/:target/read", "reminder_command", "read", z.strictObject({ target: id }));
  register("patch", "/reminders/preferences", "reminder_command", "preferences", z.strictObject({ pushEnabled: z.boolean() }));
  const device = z.strictObject({ token: z.string().min(20).max(4096) });
  register("post", "/reminders/devices", "reminder_command", "register", device);
  register("delete", "/reminders/devices", "reminder_command", "unregister", device);

  router.get("/private-files/status", async (req, res) => {
    const token = bearer(req);
    res.set("Cache-Control", "no-store");
    if (!token || !await authenticate(token)) {
      res.status(401).json({ error: { code: "UNAUTHENTICATED" } });
      return;
    }
    res.json({ data: { enabled: store.storageEnabled } });
  });

  router.post("/private-files/:parentType/:parentKey/:operation", raw, async (req, res) => {
    res.set("Cache-Control", "no-store");
    const token = bearer(req);
    if (!token || !await authenticate(token)) {
      res.status(401).json({ error: { code: "UNAUTHENTICATED" } });
      return;
    }
    const parent = z.strictObject({
      parentType: z.enum(["record", "asset"]), parentKey: id, operation: z.enum(["upload", "download"]),
    }).safeParse(req.params);
    if (!parent.success) {
      res.status(400).json({ error: { code: "INVALID_FILE_REQUEST" } });
      return;
    }
    if (!store.storageEnabled) {
      res.status(503).json({ error: { code: "FILE_STORAGE_UNAVAILABLE" } });
      return;
    }
    const { operation, parentType, parentKey } = parent.data;
    const params = { parent_type: parentType, parent_key: parentKey };
    if (operation === "download") {
      const { data, error } = await store.command(token, "private_file_command", { operation, ...params });
      if (error) {
        res.status(statusMap[error.code] ?? 503).json({ error: { code: "FILE_UNAVAILABLE" } });
        return;
      }
      const url = await store.downloadFile((data as { id: string }).id);
      res.status(url ? 200 : 503).json(url ? { data: { url } } : { error: { code: "FILE_UNAVAILABLE" } });
      return;
    }
    const checked = Buffer.isBuffer(req.body) ? await validateFile(req.body) : null;
    if (!checked) {
      res.status(415).json({ error: { code: "INVALID_FILE" } });
      return;
    }
    const reservation = await store.command(token, "private_file_command", {
      operation: "reserve", ...params, file_bytes: checked.bytes.length, content_type: checked.type,
    });
    if (reservation.error) {
      res.status(statusMap[reservation.error.code] ?? 503).json({ error: { code: "FILE_RESERVATION_FAILED" } });
      return;
    }
    const fileKey = (reservation.data as { id: string }).id;
    let complete = false;
    try {
      if (await store.uploadFile(fileKey, checked.bytes, checked.type)) {
        const finalized = await store.command(token, "private_file_command", {
          operation: "finalize", ...params, file_key: fileKey,
        });
        complete = !finalized.error;
      }
    } finally {
      if (!complete) await store.command(token, "private_file_command", { operation: "abort", ...params, file_key: fileKey });
    }
    res.status(complete ? 201 : 503).json(complete ? { data: { id: fileKey } } : { error: { code: "UPLOAD_FAILED" } });
  });

  router.post("/internal/reminder-worker", async (req, res) => {
    const token = bearer(req);
    if (!token || !store.runWorker || !await store.runWorker(token)) {
      res.sendStatus(404);
      return;
    }
    res.sendStatus(204);
  });

  return router;
}
