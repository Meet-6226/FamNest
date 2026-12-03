import Link from "next/link";
import { authClient } from "../lib/auth";
import { authenticate, logout, updateProfile } from "./actions";

const notices: Record<string, string> = {
  failed: "The request could not be completed. Check your details and try again.",
  verify: "Check your inbox to verify your account.",
  recovery: "If an account exists, a recovery link will arrive by email.",
  updated: "Password updated.",
  saved: "Profile saved.",
};

export default async function Home({ searchParams }: {
  searchParams: Promise<{ mode?: string; notice?: string }>;
}) {
  const { mode, notice } = await searchParams;
  if (!process.env.SUPABASE_URL || !process.env.SUPABASE_PUBLISHABLE_KEY || !process.env.API_URL || !process.env.APP_ORIGIN) {
    return <main><article><h1>FamNest</h1><p>Set the web environment variables to connect your workspace.</p></article></main>;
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

  return <main><article>
    <p className="font-semibold text-teal-800 dark:text-teal-300">FamNest</p>
    <h1>{title}</h1>
    {notice && Object.hasOwn(notices, notice) && <p role="status">{notices[notice]}</p>}
    {signedIn && !reset ? <>
      <nav aria-label="Workspaces"><Link href="/workspace">Tasks and calendar</Link><Link href="/families">Family workspaces</Link></nav>
      {profile ? <form action={updateProfile}>
        <label>Display name<input name="displayName" defaultValue={profile.displayName} maxLength={80} required /></label>
        <label>Time zone<input name="timezone" defaultValue={profile.timezone} maxLength={64} required /></label>
        <button>Save profile</button>
      </form> : <p role="status">Profile unavailable. <Link href="/">Try again</Link>.</p>}
      <form action={logout}><button>Sign out</button></form>
    </> : <>
      <form action={authenticate}>
        <input type="hidden" name="mode" value={reset ? "reset" : register ? "register" : forgot ? "forgot" : "login"} />
        {!reset && <label>Email<input type="email" name="email" autoComplete="email" required /></label>}
        {!forgot && <label>Password<input type="password" name="password" autoComplete={reset || register ? "new-password" : "current-password"} minLength={reset || register ? 8 : undefined} required /></label>}
        <button>{forgot ? "Send recovery link" : title}</button>
      </form>
      {!reset && <>
        {process.env.GOOGLE_SIGN_IN === "true" && <form action={authenticate}><button name="mode" value="google">Continue with Google</button></form>}
        <nav aria-label="Account"><Link href="/">Sign in</Link><Link href="/?mode=register">Register</Link><Link href="/?mode=forgot">Forgot password</Link></nav>
      </>}
    </>}
  </article></main>;
}
