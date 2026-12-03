import assert from "node:assert/strict";

function env(name) {
  const value = process.env[name];
  assert.ok(value, "Set " + name + " in the hosted test environment");
  return value;
}

const supabase = new URL(env("SUPABASE_URL"));
assert.equal(supabase.protocol, "https:", "Use the hosted development project");
const api = new URL(process.env.API_URL ?? "http://127.0.0.1:4000");
const apikey = env("SUPABASE_PUBLISHABLE_KEY");

async function signIn(account) {
  const email = env("TEST_EMAIL_" + account);
  const password = env("TEST_PASSWORD_" + account);
  const response = await fetch(new URL("/auth/v1/token?grant_type=password", supabase), {
    method: "POST",
    headers: { apikey, "Content-Type": "application/json" },
    body: JSON.stringify({ email, password }),
    signal: AbortSignal.timeout(15_000),
  });
  assert.equal(response.status, 200, "Sign-in failed for test account " + account);
  const session = await response.json();
  return { id: session.user.id, authorization: "Bearer " + session.access_token };
}

const [a, b] = await Promise.all([signIn("A"), signIn("B")]);
assert.notEqual(a.id, b.id, "Use two distinct test accounts");

async function profile(authorization) {
  return fetch(new URL("/api/v1/profile", api), {
    headers: { authorization },
    signal: AbortSignal.timeout(15_000),
  });
}

for (const user of [a, b]) {
  const response = await profile(user.authorization);
  assert.equal(response.status, 200, "The API should return each caller's profile");
  assert.equal((await response.json()).data.id, user.id, "Profile must match the verified identity");
}
assert.equal((await profile("Bearer invalid")).status, 401, "Reject an invalid JWT");

const crossProfile = new URL("/rest/v1/profiles", supabase);
crossProfile.searchParams.set("select", "id");
crossProfile.searchParams.set("id", "eq." + b.id);
const denied = await fetch(crossProfile, {
  headers: { apikey, authorization: a.authorization },
  signal: AbortSignal.timeout(15_000),
});
assert.equal(denied.status, 200);
assert.deepEqual(await denied.json(), [], "RLS must hide B's profile from A");
console.log("Hosted profile checks passed for two users");
