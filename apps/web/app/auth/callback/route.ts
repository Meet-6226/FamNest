import { NextResponse } from "next/server";
import { authClient } from "../../../lib/auth";

export async function GET(request: Request) {
  const params = new URL(request.url).searchParams;
  const code = params.get("code");
  const target = new URL("/", process.env.APP_ORIGIN);
  if (!code) {
    target.searchParams.set("notice", "failed");
  } else {
    const { error } = await (await authClient()).auth.exchangeCodeForSession(code);
    if (error) target.searchParams.set("notice", "failed");
    else if (params.get("mode") === "reset") target.searchParams.set("mode", "reset");
    else target.pathname = "/workspace";
  }
  return NextResponse.redirect(target);
}
