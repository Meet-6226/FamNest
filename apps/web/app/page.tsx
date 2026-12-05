import Link from "next/link";
import { Brand, Shell, type Family } from "./ui/shell";
import { ThemeControl } from "./ui/theme";
import { familyRequest } from "./families/request";
import { authClient } from "../lib/auth";
import { authenticate, deleteAccount, logout, updateProfile } from "./actions";

const notices: Record<string, string> = {
  failed: "The request could not be completed. Check your details and try again.",
  verify: "Check your inbox to verify your account.",
  recovery: "If an account exists, a recovery link will arrive by email.",
  updated: "Password updated.",
  saved: "Profile saved.",
  deleted: "Your account was deleted.",
  "sign-in-again": "Sign out and sign in again before deleting your account.",
  "transfer-first": "Transfer or delete the family workspaces you own before deleting your account.",
  "delete-unavailable": "Account deletion is unavailable. Try again later.",
};

export default async function Home({ searchParams }: {
  searchParams: Promise<{ mode?: string; notice?: string }>;
}) {
  const { mode, notice } = await searchParams;
  if (!process.env.SUPABASE_URL || !process.env.SUPABASE_PUBLISHABLE_KEY || !process.env.API_URL || !process.env.APP_ORIGIN) {
    return <main className="app-main"><section className="panel"><h1>FamNest</h1><p>Set the web environment variables to connect your workspace.</p></section></main>;
  }
  const { data: { session } } = await (await authClient(false)).auth.getSession();
  const response = session && mode !== "reset" ? await fetch(new URL("/api/v1/profile", process.env.API_URL), {
    headers: { Authorization: "Bearer " + session.access_token },
    cache: "no-store",
  }).catch(() => null) : null;
  const profile = response?.ok ? (await response.json()).data : null;
  const signedIn = session && response?.status !== 401;
  const reset = mode === "reset" && signedIn;
  const register = mode === "register";
  const forgot = mode === "forgot";
  const title = reset ? "Choose a new password" : signedIn ? "Your profile" : register ? "Create your account" : forgot ? "Reset your password" : "Sign in";

  const status = notice && Object.hasOwn(notices, notice) ? notices[notice] : null;
  if (signedIn && !reset) {
    const familiesResponse = await familyRequest("/families");
    const families: Family[] = familiesResponse?.ok ? (await familiesResponse.json()).data : [];
    return <Shell active="settings" families={families}>
      <div className="page-heading"><div><h1>Account settings</h1><p className="muted">Manage your profile and sign-in session.</p></div></div>
      {status && <p role="status" className="notice">{status}</p>}
      <div className="split-view">
        <section className="panel"><h2>Session</h2>
          <p className="muted">Signed in as {session.user.email}</p>
          <form action={logout}><button className="secondary">Sign out</button></form>
        </section>
        <section className="panel"><h2>Profile</h2>
          {profile ? <form action={updateProfile}>
            <label>Display name<input name="displayName" defaultValue={profile.displayName} maxLength={80} required /></label>
            <label>Time zone<input name="timezone" defaultValue={profile.timezone} maxLength={64} required /></label>
            <button>Save profile</button>
          </form> : <p role="status">Profile unavailable. <Link href="/">Try again</Link>.</p>}
        </section>
      </div>
      <section className="panel">
        <h2>Account data</h2>
        <div className="cluster">
          <a className="button secondary" href="/settings/export" download>Export personal data</a>
          <a className="button secondary" href="/settings/tasks.csv" download>Export personal tasks (CSV)</a>
        </div>
        <details><summary>Delete account</summary>
          <form action={deleteAccount}>
            <p className="muted">Personal data will be removed. Shared household activity will stay with the family.</p>
            <label>Type DELETE MY ACCOUNT to confirm<input name="confirmation" required pattern="DELETE MY ACCOUNT" /></label>
            <button className="secondary danger">Permanently delete account</button>
          </form>
        </details>
      </section>
    </Shell>;
  }

  return <main className="auth-screen">
    <section className="auth-side"><Link href="/welcome" aria-label="About FamNest"><Brand /></Link><div>
      <h2>Make room for family life.</h2>
      <p>Keep household tasks, shared shopping lists, and family plans in one workspace.</p>
    </div></section>
    <section className="auth-content">
      <div className="page-heading"><h1>{title}</h1><ThemeControl /></div>
      {status && <p role="status" className={"notice" + (notice === "failed" ? " error" : "")}>{status}</p>}
      <form action={authenticate}>
        <input type="hidden" name="mode" value={reset ? "reset" : register ? "register" : forgot ? "forgot" : "login"} />
        {!reset && <label>Email<input type="email" name="email" autoComplete="email" required /></label>}
        {!forgot && <label>Password<input type="password" name="password" autoComplete={reset || register ? "new-password" : "current-password"} minLength={reset || register ? 8 : undefined} required /></label>}
        <button>{forgot ? "Send recovery link" : title}</button>
      </form>
      {!reset && <>
        {process.env.GOOGLE_SIGN_IN === "true" && <form action={authenticate}><button className="secondary" name="mode" value="google">Continue with Google</button></form>}
        <nav aria-label="Account"><Link href="/">Sign in</Link><Link href="/?mode=register">Register</Link><Link href="/?mode=forgot">Forgot password</Link></nav>
      </>}
    </section>
  </main>;
}
