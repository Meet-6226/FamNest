import Link from "next/link";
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
  if (!response?.ok) return <main><article><h1>Family workspaces</h1><p>Sign in to load your workspaces.</p><Link href="/">Go to account</Link></article></main>;

  const { data: families } = await response.json() as { data: Member[] };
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

  return <main className="max-w-3xl"><article>
    <nav aria-label="Workspaces"><Link href="/">Personal</Link>{families.map(item =>
      <Link key={item.id} href={"/families?family=" + item.id} aria-current={item.id === selected?.id ? "page" : undefined}>{item.name}</Link>
    )}</nav>
    <h1>{selected?.name ?? "Family workspaces"}</h1>
    {failed && <p role="alert">Could not complete that family request. Check your permissions or invitation and try again.</p>}
    {selected ? <>
      <h2 className="text-xl font-semibold">Members</h2>
      {!membersResponse?.ok && <p role="status">Could not load members. <Link href={"/families?family=" + selected.id}>Try again</Link>.</p>}
      <ul className="space-y-4">{members.map(member => <li key={member.id} className="space-y-2 border-b pb-4">
        <p>{member.name} <span className="capitalize">({member.role})</span></p>
        {member.role !== "owner" && selected.role === "owner" && <div className="flex flex-wrap gap-2">
          <FamilyForm operation="role" family={selected.id} target={member.id}>
            <button name="value" value={member.role === "admin" ? "member" : "admin"}>{member.role === "admin" ? "Make member" : "Make admin"}</button>
          </FamilyForm>
          <FamilyForm operation="transfer" family={selected.id} target={member.id}><button>Transfer ownership</button></FamilyForm>
        </div>}
        {member.role !== "owner" && (selected.role === "owner" || member.id === self) &&
          <FamilyForm operation="remove" family={selected.id} target={member.id}><button>{member.id === self ? "Leave family" : "Remove member"}</button></FamilyForm>}
      </li>)}</ul>
      {canInvite && <>
        <FamilyForm operation="rename" family={selected.id}>
          <label>Family name<input name="value" required maxLength={80} defaultValue={selected.name} /></label>
          <button>Save family name</button>
        </FamilyForm>
        <h2 className="text-xl font-semibold">Invitations</h2>
        <InviteForm key={selected.id} family={selected.id} />
        {!invitationsResponse?.ok && <p role="status">Could not load pending invitations.</p>}
        {invitations.map(invite => <FamilyForm key={invite.id} operation="cancel" family={selected.id} target={invite.id}>
          <p>{invite.email} · expires {new Date(invite.expiresAt).toISOString().slice(0, 10)} UTC</p>
          <button>Cancel invitation</button>
        </FamilyForm>)}
      </>}
      {selected.role === "owner" && <details><summary>Delete family</summary>
        <FamilyForm operation="delete" family={selected.id}>
          <label>Type DELETE to confirm<input name="value" required pattern="DELETE" /></label>
          <button>Permanently delete family</button>
        </FamilyForm>
      </details>}
    </> : <>
      {families.length === 0 && <p>Create a workspace or use an invitation from your household.</p>}
      <FamilyForm operation="create">
        <label>Family name<input name="value" required maxLength={80} /></label>
        <button>Create family</button>
      </FamilyForm>
      <RedeemForm />
    </>}
  </article></main>;
}
