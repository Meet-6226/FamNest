import { jest } from "@jest/globals";
import request from "supertest";
import { createApp } from "../src/app.ts";

const profile = jest.fn();
const app = createApp({
  authenticate: async token => token === "verified-token" ? "user-a" : null,
  profile,
});
const route = "/api/v1/profile";
const bearer = { Authorization: "Bearer verified-token" };

beforeEach(() => profile.mockReset());

test.each([undefined, "Bearer invalid", "Bearer expired"])("rejects unverified identity %s", async authorization => {
  const call = request(app).get(route);
  if (authorization) call.set("Authorization", authorization);
  await call.expect(401);
  expect(profile).not.toHaveBeenCalled();
});

test("reads the profile of the verified caller", async () => {
  profile.mockResolvedValue({ id: "user-a", displayName: "Family member" });
  const result = await request(app).get(route).set(bearer).expect("Cache-Control", "no-store").expect(200);
  expect(result.body.data.id).toBe("user-a");
  expect(profile).toHaveBeenCalledWith("verified-token", "user-a");
});

test.each([{ id: "user-b" }, { displayName: " " }, { timezone: "Missing/Zone" }, {}])(
  "rejects invalid and unrecognized fields %j",
  async body => {
    await request(app).patch(route).set(bearer).send(body).expect(400);
    expect(profile).not.toHaveBeenCalled();
  },
);

test("normalizes display name and updates only the caller", async () => {
  profile.mockResolvedValue({ id: "user-a", displayName: "Asha", timezone: "Asia/Kolkata" });
  await request(app).patch(route).set(bearer).send({ displayName: " Asha ", timezone: "Asia/Kolkata" }).expect(200);
  expect(profile).toHaveBeenCalledWith("verified-token", "user-a", { displayName: "Asha", timezone: "Asia/Kolkata" });
});

test("does not expose identity provider errors", async () => {
  profile.mockRejectedValue(new Error("database connection details"));
  const result = await request(app).get(route).set(bearer).expect(503);
  expect(result.body.error.code).toBe("SERVICE_UNAVAILABLE");
  expect(result.text).not.toContain("database connection details");
});
