import { expect, test } from "@playwright/test";

test("sign-in, registration and recovery are reachable using the keyboard", async ({ page }) => {
  await page.goto("/");
  await expect(page.getByRole("heading", { name: "Sign in", exact: true })).toBeVisible();
  const register = page.getByRole("link", { name: "Register" });
  await register.focus();
  await register.press("Enter");
  await expect(page.getByRole("heading", { name: "Create your account" })).toBeVisible();
  const recovery = page.getByRole("link", { name: "Forgot password" });
  await recovery.focus();
  await recovery.press("Enter");
  await expect(page.getByRole("button", { name: "Send recovery link" })).toBeVisible();
  await expect(page.getByLabel("Password", { exact: true })).toHaveCount(0);
});

test("public sign-in fits a narrow phone viewport", async ({ page }) => {
  await page.setViewportSize({ width: 360, height: 780 });
  await page.goto("/");
  await expect(page.getByLabel("Email", { exact: true })).toBeVisible();
  await expect(page.getByRole("button", { name: "Sign in", exact: true })).toBeVisible();
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBeLessThanOrEqual(360);
});

test("a signed-out browser cannot subscribe to a workspace", async ({ request }) => {
  const response = await request.get("/workspace/updates?family=8d193a33-432f-4611-bc4d-ce4777f064f8");
  expect(response.status()).toBe(401);
});

test("the Stitch-inspired landing links to the existing registration flow on mobile", async ({ page }) => {
  await page.setViewportSize({ width: 360, height: 780 });
  await page.goto("/welcome");
  await expect(page.getByRole("heading", { name: "Everything your family needs, in one place." })).toBeVisible();
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBeLessThanOrEqual(360);
  await page.getByRole("link", { name: "Get started", exact: true }).click();
  await expect(page.getByRole("heading", { name: "Create your account" })).toBeVisible();
});
