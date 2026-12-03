import { jest } from "@jest/globals";
import request from "supertest";
import { createApp } from "../src/app.ts";

const family = jest.fn();
const app = createApp({
  authenticate: async token => token === "verified" ? "user-a" : null,
  profile: jest.fn(),
  family,
});
const base = "/api/v1/families";
const auth = { Authorization: "Bearer verified" };
const id = "8d193a33-432f-4611-bc4d-ce4777f064f8";

beforeEach(() => family.mockReset());

test("requires an authenticated caller and a valid family ID", async () => {
  await request(app).get(base).expect(401);
  await request(app).get(base + "/invalid/members").set(auth).expect(400);
  expect(family).not.toHaveBeenCalled();
});

test("creates a family and returns its ID", async () => {
  family.mockResolvedValue({ data: { id }, error: null });
  await request(app).post(base).set(auth).send({ name: " Home " }).expect(201, { data: { id } });
  expect(family).toHaveBeenCalledWith("verified", { operation: "create", value: "Home" });
});

test("maps an inaccessible family to a generic 404", async () => {
  family.mockResolvedValue({ data: null, error: { code: "P0002", details: "private data" } });
  const result = await request(app).get(base + "/" + id + "/members").set(auth).expect(404);
  expect(result.body).toEqual({ error: { code: "FAMILY_OPERATION_FAILED" } });
});
