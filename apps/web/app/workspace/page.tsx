import Link from "next/link";
import type { ReactNode } from "react";
import { familyRequest } from "../families/request";
import { authClient } from "../../lib/auth";
import { updateWorkspace } from "./actions";
import { RefreshWorkspace } from "./refresh";

type Family = { id: string; name: string; role: string };
type Member = { id: string; name: string };
type Task = { id: string; title: string; owner_id: string; assigned_to: string | null; due_at: string | null; cadence: string | null; completed_at: string | null };
type Item = { id: string; label: string; quantity: string | null; purchased_at: string | null };
type Overview = {
  tasks: Task[];
  lists: { id: string; name: string; items: Item[] }[];
  events: { id: string; title: string; starts_at: string; ends_at: string; source: "task" | "event"; owner_id: string | null }[];
};

function WorkspaceForm({ action, family, target, list, children }: {
  action: string; family?: string; target?: string; list?: string; children: ReactNode;
}) {
  return <form action={updateWorkspace}>
    <input type="hidden" name="action" value={action} />
    {family && <input type="hidden" name="family" value={family} />}
    {target && <input type="hidden" name="target" value={target} />}
    {list && <input type="hidden" name="list" value={list} />}
    {children}
  </form>;
}

function Assignee({ members, current }: { members: Member[]; current?: string | null }) {
  return <label>Assigned to<select name="assignee" defaultValue={current ?? ""} className="min-h-11 rounded-lg border px-3">
    <option value="">Unassigned</option>
    {members.map(member => <option key={member.id} value={member.id}>{member.name}</option>)}
  </select></label>;
}

const calendarTime = new Intl.DateTimeFormat("en", { dateStyle: "medium", timeStyle: "short", timeZone: "UTC" });
const time = (value: string) => calendarTime.format(new Date(value));

export default async function Workspace({ searchParams }: {
  searchParams: Promise<{ family?: string; failed?: string }>;
}) {
  const query = await searchParams;
  const familiesResponse = await familyRequest("/families");
  if (!familiesResponse?.ok) return <main><article><h1>Workspace unavailable</h1><Link href="/">Go to account</Link></article></main>;
  const { data: families } = await familiesResponse.json() as { data: Family[] };
  const scope = families.find(item => item.id === query.family);
  const family = scope?.id;
  const [response, membersResponse, session] = await Promise.all([
    familyRequest("/coordination" + (family ? "?family=" + family : "")),
    family ? familyRequest("/families/" + family + "/members") : null,
    (await authClient(false)).auth.getSession(),
  ]);
  const overview = response?.ok ? (await response.json() as { data: Overview }).data : null;
  const members: Member[] = membersResponse?.ok ? (await membersResponse.json()).data : [];
  const actor = session.data.session?.user.id;
  const manager = scope?.role === "owner" || scope?.role === "admin";

  return <main className="max-w-5xl space-y-5">
    {family && <RefreshWorkspace />}
    <article>
      <nav aria-label="Workspaces">
        <Link href="/">Account</Link><Link href="/families">Manage families</Link>
        <Link href="/workspace" aria-current={!family ? "page" : undefined}>Personal</Link>
        {families.map(item => <Link key={item.id} href={"/workspace?family=" + item.id}
          aria-current={item.id === family ? "page" : undefined}>{item.name}</Link>)}
      </nav>
      <h1>{scope?.name ?? "Personal workspace"}</h1>
      {query.family && !family && <p role="status">That family workspace is unavailable.</p>}
      {query.failed && <p role="alert">Could not save the change. Check access and the entered values.</p>}
      {!overview && <p role="status">Could not load tasks or calendar. <Link href={family ? "/workspace?family=" + family : "/workspace"}>Reload workspace</Link>.</p>}
    </article>
    {overview && <>
      <article>
        <h2 className="text-2xl font-semibold">Tasks</h2>
        <WorkspaceForm action="task" family={family}>
          <label>Task name<input name="title" maxLength={120} required /></label>
          <label>Due date and time (UTC)<input name="time" type="datetime-local" /></label>
          <label>Repeats<select name="cadence" className="min-h-11 rounded-lg border px-3">
            <option value="">Does not repeat</option><option value="daily">Daily</option>
            <option value="weekly">Weekly</option><option value="monthly">Monthly</option>
          </select></label>
          {family && <Assignee members={members} />}
          <button>Add task</button>
        </WorkspaceForm>
        {overview.tasks.length === 0 && <p>No tasks yet.</p>}
        <ul className="space-y-4">{overview.tasks.map(task => {
          const canEdit = task.owner_id === actor || manager;
          return <li key={task.id} className="space-y-3 border-t pt-3">
            <p className="font-medium">{task.title}</p>
            <p>{task.completed_at ? "Completed" : task.due_at && Date.parse(task.due_at) < Date.now() ? "Overdue" : "Open"}
              {task.due_at && " · " + time(task.due_at) + " UTC"}{task.cadence && " · " + task.cadence}
              {task.assigned_to && " · " + (members.find(member => member.id === task.assigned_to)?.name ?? "Assignment unavailable")}</p>
            {!task.completed_at && <div className="flex flex-wrap items-end gap-2">
              {(canEdit || task.assigned_to === actor) &&
                <WorkspaceForm action="complete" family={family} target={task.id}><button>Complete</button></WorkspaceForm>}
              {canEdit && <>
                {family && <WorkspaceForm action="assign" family={family} target={task.id}>
                  <Assignee members={members} current={task.assigned_to} /><button>Save assignment</button>
                </WorkspaceForm>}
                <WorkspaceForm action="delete-task" family={family} target={task.id}><button>Delete task</button></WorkspaceForm>
              </>}
            </div>}
          </li>;
        })}</ul>
      </article>
      {family && <article>
        <h2 className="text-2xl font-semibold">Shopping</h2>
        <WorkspaceForm action="list" family={family}><label>List name<input name="title" required maxLength={120} /></label><button>Create list</button></WorkspaceForm>
        {overview.lists.length === 0 && <p>No active shopping lists.</p>}
        {overview.lists.map(list => <section key={list.id} className="space-y-4 border-t pt-4">
          <h3 className="text-lg font-semibold">{list.name}</h3>
          <WorkspaceForm action="item" family={family} list={list.id}>
            <label>Item<input name="title" required maxLength={120} /></label>
            <label>Quantity<input name="quantity" maxLength={40} /></label>
            <button>Add item</button>
          </WorkspaceForm>
          <ul className="space-y-3">{list.items.map(item => <li key={item.id} className="space-y-2">
            <p>{item.label}{item.quantity && " · " + item.quantity}{item.purchased_at && " · Purchased"}</p>
            <div className="flex flex-wrap gap-2">
              <WorkspaceForm action="purchase" family={family} list={list.id} target={item.id}>
                <button name="purchased" value={item.purchased_at ? "false" : "true"}>{item.purchased_at ? "Mark unpurchased" : "Mark purchased"}</button>
              </WorkspaceForm>
              <WorkspaceForm action="remove-item" family={family} list={list.id} target={item.id}><button>Remove item</button></WorkspaceForm>
            </div>
          </li>)}</ul>
          <WorkspaceForm action="archive" family={family} target={list.id}><button>Archive list</button></WorkspaceForm>
        </section>)}
      </article>}
      <article>
        <h2 className="text-2xl font-semibold">Calendar agenda</h2>
        <WorkspaceForm action="event" family={family}>
          <label>Event name<input name="title" required maxLength={120} /></label>
          <label>Starts (UTC)<input name="time" required type="datetime-local" /></label>
          <label>Ends (UTC)<input name="end" type="datetime-local" /></label>
          <button>Add event</button>
        </WorkspaceForm>
        {overview.events.length === 0 && <p>No upcoming events or task deadlines.</p>}
        <ul className="space-y-3">{overview.events.map(event => <li key={event.source + event.id} className="border-t pt-3">
          <p>{event.title} · {event.source === "task" ? "Task deadline" : "Event"}</p>
          <p>{time(event.starts_at)} UTC{event.ends_at !== event.starts_at && " to " + time(event.ends_at) + " UTC"}</p>
          {event.source === "event" && (manager || event.owner_id === actor) &&
            <WorkspaceForm action="remove-event" family={family} target={event.id}><button>Delete event</button></WorkspaceForm>}
        </li>)}</ul>
      </article>
    </>}
  </main>;
}
