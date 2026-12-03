import { jest } from "@jest/globals";
import request from "supertest";
import { recentlyAuthenticated } from "../src/account.ts";
import { createApp } from "../src/app.ts";

const store = { export: jest.fn(), delete: jest.fn() };
const app = createApp({
  authenticate: async token => token === "verified" ? "user-a" : null,
  profile: jest.fn(),
  account: store,
});
const headers = { Authorization: "Bearer verified" };

beforeEach(() => jest.resetAllMocks());

test("requires confirmation before sending an account deletion to the store", async () => {
  await request(app).delete("/api/v1/profile/account").set(headers).send({ confirmation: "DELETE" }).expect(400);
  expect(store.delete).not.toHaveBeenCalled();
});

test("blocks deletion if family ownership must be transferred", async () => {
  store.delete.mockResolvedValue("owns-family");
  await request(app).delete("/api/v1/profile/account").set(headers)
    .send({ confirmation: "DELETE MY ACCOUNT" }).expect(409);
  expect(store.delete).toHaveBeenCalledWith("user-a", "verified");
});

test("exports personal metadata as a non-cacheable attachment", async () => {
  store.export.mockResolvedValue({ personalTasks: [] });
  await request(app).get("/api/v1/profile/export").set(headers)
    .expect("Cache-Control", "private, no-store").expect("Content-Disposition", /attachment/).expect(200);
});

test("accepts recent sign-in and rejects token refresh as reauthentication", () => {
  const token = (method, timestamp) =>
    "header." + Buffer.from(JSON.stringify({ amr: [{ method, timestamp }] })).toString("base64url") + ".signature";
  expect(recentlyAuthenticated(token("password", 950), 1000)).toBe(true);
  expect(recentlyAuthenticated(token("token_refresh", 950), 1000)).toBe(false);
  expect(recentlyAuthenticated(token("oauth", 650), 1000)).toBe(false);
});
