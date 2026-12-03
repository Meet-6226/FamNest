import { jest } from "@jest/globals";
import request from "supertest";
import { createApp } from "../src/app.ts";

const execute = jest.fn();
const app = createApp({
  authenticate: async token => token === "verified" ? "user-a" : null,
  profile: jest.fn(),
  coordination: execute,
});
const auth = { Authorization: "Bearer verified" };
const task = "8d193a33-432f-4611-bc4d-ce4777f064f8";

beforeEach(() => execute.mockReset());

test("requires authentication for the workspace overview", async () => {
  await request(app).get("/api/v1/coordination").expect(401);
  expect(execute).not.toHaveBeenCalled();
});

test("rejects recurring tasks without a scheduled occurrence", async () => {
  await request(app).post("/api/v1/tasks").set(auth).send({ title: "Laundry", cadence: "weekly" }).expect(400);
  expect(execute).not.toHaveBeenCalled();
});

test("passes the caller's task completion to the authorized command", async () => {
  execute.mockResolvedValue({ data: { id: task }, error: null });
  await request(app).post("/api/v1/tasks/" + task + "/complete").set(auth).send({}).expect(200);
  expect(execute).toHaveBeenCalledWith("verified", {
    operation: "task-complete", target: task, family: undefined, input: {},
  });
});

test("rejects string purchase state before calling the database", async () => {
  await request(app).patch("/api/v1/shopping-lists/" + task + "/items/" + task).set(auth)
    .send({ family: task, purchased: "false" }).expect(400);
  expect(execute).not.toHaveBeenCalled();
});
