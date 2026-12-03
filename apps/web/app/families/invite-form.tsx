"use client";

import { useActionState } from "react";
import { inviteMember } from "./actions";

export function InviteForm({ family }: { family: string }) {
  const [state, action, pending] = useActionState(inviteMember, {});
  return <form action={action}>
    <input type="hidden" name="family" value={family} />
    <label>Invite by email<input name="email" type="email" required maxLength={254} /></label>
    <button disabled={pending}>{pending ? "Creating invitation…" : "Create invitation"}</button>
    {state.error && <p role="status">{state.error}</p>}
    {state.token && <div className="space-y-3">
      <label>One-time invitation code
        <input readOnly value={state.token} onFocus={event => event.currentTarget.select()} />
      </label>
      <label>Invitation link for a signed-in member
        <input readOnly value={window.location.origin + "/families#invite=" + state.token} onFocus={event => event.currentTarget.select()} />
      </label>
    </div>}
  </form>;
}
