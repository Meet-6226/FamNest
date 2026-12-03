import { jest } from "@jest/globals";
import request from "supertest";
import { PDFDocument } from "pdf-lib";
import { createApp } from "../src/app.ts";

const target = "8d193a33-432f-4611-bc4d-ce4777f064f8";
const creds = { Authorization: "Bearer verified" };
const api = "/api/v1";
const command = jest.fn();
const uploadFile = jest.fn();
const downloadFile = jest.fn();
const app = createApp({
  authenticate: async token => token === "verified" ? "user-a" : null,
  profile: jest.fn(),
  records: { command, uploadFile, downloadFile, storageEnabled: true },
});

beforeEach(() => jest.resetAllMocks());

test("requires authentication before listing a vault", async () => {
  await request(app).get(api + "/vault?kind=document").expect(401);
  expect(command).not.toHaveBeenCalled();
});

test("rejects malformed upload before reserving an object", async () => {
  await request(app).post(api + "/private-files/record/" + target + "/upload")
    .set(creds).set("Content-Type", "application/octet-stream").send(Buffer.from("%PDF-not-valid")).expect(415);
  expect(command).not.toHaveBeenCalled();
});

test("uploads and finalizes a parseable synthetic PDF", async () => {
  const pdf = await PDFDocument.create();
  pdf.addPage();
  const body = Buffer.from(await pdf.save());
  command.mockResolvedValue({ data: { id: target }, error: null });
  uploadFile.mockResolvedValue(true);
  await request(app).post(api + "/private-files/record/" + target + "/upload")
    .set(creds).set("Content-Type", "application/octet-stream").send(body).expect(201);
  expect(command).toHaveBeenNthCalledWith(1, "verified", "private_file_command", expect.objectContaining({
    operation: "reserve", file_bytes: body.length, content_type: "application/pdf",
  }));
  expect(uploadFile).toHaveBeenCalledWith(target, body, "application/pdf");
  expect(command).toHaveBeenNthCalledWith(2, "verified", "private_file_command", expect.objectContaining({
    operation: "finalize", file_key: target,
  }));
});

test("does not sign a URL if the database denies file access", async () => {
  command.mockResolvedValue({ data: null, error: { code: "P0002" } });
  await request(app).post(api + "/private-files/record/" + target + "/download").set(creds).expect(404);
  expect(downloadFile).not.toHaveBeenCalled();
});
