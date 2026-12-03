import Link from "next/link";
import { Shell, workspaceHref, type Family } from "../ui/shell";
import type { ReactNode } from "react";
import { changeFamily } from "./actions";
import { RedeemForm } from "./redeem-form";
import { InviteForm } from "./invite-form";
import { familyRequest } from "./request";
import { authClient } from "../../lib/auth";

type Member = { id: string; name: string; role: "owner" | "admin" | "member" };
type Invitation = { id: string; email: string; expiresAt: string };

function FamilyForm({ operation, family, target, children }: {
  operation?: string; family?: string; target?: string; children: ReactNode;
}) {
  return <form action={changeFamily}>
    {operation && <input type="hidden" name="operation" value={operation} />}
    {family && <input type="hidden" name="family" value={family} />}
    {target && <input type="hidden" name="target" value={target} />}
    {children}
  </form>;
}

export default async function FamilyPage({ searchParams }: {
  searchParams: Promise<{ family?: string; failed?: string }>;
}) {
  const { family, failed } = await searchParams;
  const response = await familyRequest("/families");
  if (!response?.ok) return <Shell active="families"><section className="panel"><h1>Family workspaces</h1><p>Sign in to load your workspaces.</p><Link href="/">Go to account</Link></section></Shell>;

  const { data: families } = await response.json() as { data: Family[] };
  const selected = families.find(item => item.id === family);
  const canInvite = selected?.role === "owner" || selected?.role === "admin";
  const base = "/families/" + selected?.id;
  const [membersResponse, invitationsResponse, session] = await Promise.all([
    selected ? familyRequest(base + "/members") : null,
    canInvite ? familyRequest(base + "/invitations") : null,
    (await authClient(false)).auth.getSession(),
  ]);
  const members: Member[] = membersResponse?.ok ? (await membersResponse.json()).data : [];
  const invitations: Invitation[] = invitationsResponse?.ok ? (await invitationsResponse.json()).data : [];
  const self = session.data.session?.user.id;

  return <Shell active="families" family={selected} families={families}
    action={selected && <Link className="button secondary" href={workspaceHref("overview", selected.id)}>Open workspace</Link>}>
    <div className="page-heading"><div><h1>{selected?.name ?? "My Family"}</h1><p className="muted">Manage your household members and invitations.</p></div>
      {selected && <Link className="button secondary" href="/families">All families</Link>}
    </div>
    {failed && <p role="alert" className="notice error">Could not complete that family request. Check your permissions or invitation and try again.</p>}
    {selected ? <>
      <section className="panel">
      <h2>Members</h2>
      {!membersResponse?.ok && <p role="status">Could not load members. <Link href={"/families?family=" + selected.id}>Try again</Link>.</p>}
      <ul className="space-y-4">{members.map(member => <li key={member.id} className="space-y-2 border-b pb-4">
        <div className="cluster"><span className="workspace-avatar">{member.name.slice(0, 1).toUpperCase()}</span><strong>{member.name}</strong><span className="pill capitalize">{member.role}</span></div>
        {member.role !== "owner" && selected.role === "owner" && <div className="flex flex-wrap gap-2">
          <FamilyForm operation="role" family={selected.id} target={member.id}>
            <button name="value" value={member.role === "admin" ? "member" : "admin"}>{member.role === "admin" ? "Make member" : "Make admin"}</button>
          </FamilyForm>
          <FamilyForm operation="transfer" family={selected.id} target={member.id}><button>Transfer ownership</button></FamilyForm>
        </div>}
        {member.role !== "owner" && (selected.role === "owner" || member.id === self) &&
          <FamilyForm operation="remove" family={selected.id} target={member.id}><button>{member.id === self ? "Leave family" : "Remove member"}</button></FamilyForm>}
      </li>)}</ul></section>
      {canInvite && <div className="split-view"><section className="panel"><h2>Workspace settings</h2>
        <FamilyForm operation="rename" family={selected.id}>
          <label>Family name<input name="value" required maxLength={80} defaultValue={selected.name} /></label>
          <button>Save family name</button>
        </FamilyForm>
        </section><section className="panel"><h2>Invitations</h2>
        <InviteForm key={selected.id} family={selected.id} />
        {!invitationsResponse?.ok && <p role="status">Could not load pending invitations.</p>}
        {invitations.map(invite => <FamilyForm key={invite.id} operation="cancel" family={selected.id} target={invite.id}>
          <p>{invite.email} · expires {new Date(invite.expiresAt).toISOString().slice(0, 10)} UTC</p>
          <button>Cancel invitation</button>
        </FamilyForm>)}
      </section></div>}
      {selected.role === "owner" && <details className="panel"><summary>Delete family</summary>
        <FamilyForm operation="delete" family={selected.id}>
          <label>Type DELETE to confirm<input name="value" required pattern="DELETE" /></label>
          <button className="secondary danger">Permanently delete family</button>
        </FamilyForm>
      </details>}
    </> : <>
      {families.length > 0 && <section className="panel"><h2>Your families</h2>
        <div className="cluster">{families.map(item => <Link className="button secondary" key={item.id} href={"/families?family=" + item.id}>{item.name}</Link>)}</div>
      </section>}
      <div className="overview-grid"><section className="panel"><h2>Create a family</h2>
      <FamilyForm operation="create">
        <label>Family name<input name="value" required maxLength={80} /></label>
        <button>Create family</button>
      </FamilyForm>
      </section><section className="panel"><h2>Join a family</h2><RedeemForm /></section></div>
    </>}
  </Shell>;
}
