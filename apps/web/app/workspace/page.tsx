import Link from "next/link";
import type { ReactNode } from "react";
import { CalendarDays, Check, ChevronLeft, ChevronRight, Circle, ClipboardList, Plus, ShoppingCart, UsersRound } from "lucide-react";
import { familyRequest } from "../families/request";
import { authClient } from "../../lib/auth";
import { Shell, createWorkspaceHref, recordsHref, workspaceHref, type Family, type WorkspaceView } from "../ui/shell";
import { updateWorkspace } from "./actions";
import { RefreshWorkspace } from "./refresh";

type Member = { id: string; name: string };
type Task = { id: string; title: string; owner_id: string; assigned_to: string | null; due_at: string | null; cadence: string | null; completed_at: string | null };
type Item = { id: string; label: string; quantity: string | null; purchased_at: string | null };
type Event = { id: string; title: string; starts_at: string; ends_at: string; source: "task" | "event" | "renewal" | "appointment" | "warranty" | "maintenance"; owner_id: string | null };
type Overview = { tasks: Task[]; lists: { id: string; name: string; items: Item[] }[]; events: Event[] };

function WorkspaceForm({ action, view, family, target, list, className, children }: {
  action: string; view: WorkspaceView; family?: string; target?: string; list?: string; className?: string; children: ReactNode;
}) {
  return <form action={updateWorkspace} className={className}>
    <input type="hidden" name="action" value={action} />
    <input type="hidden" name="view" value={view} />
    {family && <input type="hidden" name="family" value={family} />}
    {target && <input type="hidden" name="target" value={target} />}
    {list && <input type="hidden" name="list" value={list} />}
    {children}
  </form>;
}

function Assignee({ members, current }: { members: Member[]; current?: string | null }) {
  return <label>Assigned to<select name="assignee" defaultValue={current ?? ""}>
    <option value="">Unassigned</option>
    {members.map(member => <option key={member.id} value={member.id}>{member.name}</option>)}
  </select></label>;
}

const dateTime = new Intl.DateTimeFormat("en", { dateStyle: "medium", timeStyle: "short", timeZone: "UTC" });
const monthName = new Intl.DateTimeFormat("en", { month: "long", year: "numeric", timeZone: "UTC" });
const time = (value: string) => dateTime.format(new Date(value)) + " UTC";
const sourceName = { task: "Task deadline", event: "Event", renewal: "Document renewal", appointment: "Appointment", warranty: "Warranty expiry", maintenance: "Maintenance" };
const eventTime = (event: Event) => event.source === "task" || event.source === "event" ? time(event.starts_at) : "All day";
const dayKey = (date: Date) => date.toISOString().slice(0, 10);

function CreateItem({ view, family, members, failed, month }: {
  view: "tasks" | "calendar" | "shopping"; family?: string; members: Member[]; failed?: string; month: number;
}) {
  const isTask = view === "tasks";
  const isEvent = view === "calendar";
  const title = isTask ? "Add task" : isEvent ? "Add event" : "Create shopping list";
  const returnTo = workspaceHref(view, family) + (isEvent && month > 0 ? "&month=" + month : "");
  const errors: Record<string, string> = {
    "task-date": "Choose a due date for a repeating task.",
    "event-range": "The end time must be on or after the start time.",
    "access": "You don’t have permission to add an item to this workspace.",
    "unavailable": "FamNest couldn’t reach the service. Try again in a moment.",
  };
  return <section className="panel workspace-create" id="workspace-create" aria-labelledby="create-title">
    <div className="page-heading">
      <div><h2 id="create-title">{title}</h2><p className="muted">{family ? "This item will be shared in the selected family." : "This item will be in your personal workspace."}</p></div>
      <Link className="button secondary" href={returnTo}>Cancel</Link>
    </div>
    {failed && <p className="notice error" role="alert">{Object.hasOwn(errors, failed) ? errors[failed] : "Could not save the item. Check the fields and try again."}</p>}
    <WorkspaceForm action={isTask ? "task" : isEvent ? "event" : "list"} view={view} family={family} className="create-grid">
      <label className="create-title-field">{isTask ? "Task name" : isEvent ? "Event name" : "List name"}<input name="title" required maxLength={120} /></label>
      {isTask && <>
        <label>Due date and time (UTC)<input name="time" type="datetime-local" /></label>
        <label>Repeats<select name="cadence">
          <option value="">Does not repeat</option><option value="daily">Daily</option>
          <option value="weekly">Weekly</option><option value="monthly">Monthly</option>
        </select></label>
        {family && <Assignee members={members} />}
      </>}
      {isEvent && <>
        <label>Starts (UTC)<input name="time" type="datetime-local" required /></label>
        <label>Ends (UTC)<input name="end" type="datetime-local" /></label>
      </>}
      <div className="create-title-field"><button type="submit">{isTask ? "Save task" : isEvent ? "Save event" : "Save list"}</button></div>
    </WorkspaceForm>
  </section>;
}

function TaskBoard({ tasks, members, family, actor, manager, filter }: {
  tasks: Task[]; members: Member[]; family?: string; actor?: string; manager: boolean; filter?: string;
}) {
  const now = Date.now();
  const taskHref = workspaceHref("tasks", family);
  const visible = tasks.filter(task => filter === "mine"
    ? task.assigned_to === actor || (!task.assigned_to && task.owner_id === actor)
    : filter === "recurring" ? !!task.cadence : filter === "completed" ? !!task.completed_at : true);
  const columns = [
    { title: "To do", tasks: visible.filter(task => !task.completed_at && (!task.due_at || Date.parse(task.due_at) >= now)) },
    { title: "Overdue", tasks: visible.filter(task => !task.completed_at && task.due_at && Date.parse(task.due_at) < now) },
    { title: "Completed", tasks: visible.filter(task => task.completed_at) },
  ];
  return <>
    <nav className="segmented-links" aria-label="Task filters">
      {[[undefined, "All tasks"], ["mine", "My tasks"], ["recurring", "Recurring"], ["completed", "Completed"]].map(([value, label]) =>
        <Link key={label} href={taskHref + (value ? "&filter=" + value : "")} aria-current={filter === value ? "page" : undefined}>{label}</Link>)}
    </nav>
    <div className="board">{columns.map(column => <section className="board-column" key={column.title}>
      <div className="cluster"><h2>{column.title}</h2><span className={"pill" + (column.title === "Overdue" ? " late" : "")}>{column.tasks.length}</span></div>
      {column.tasks.length === 0 && <p className="muted small">No {column.title.toLowerCase()} tasks.</p>}
      {column.tasks.map(task => {
        const canEdit = task.owner_id === actor || manager;
        return <div className="surface task-card" key={task.id}>
          <h3>{task.title}</h3>
          {task.due_at && <p className="muted small">{time(task.due_at)}</p>}
          {task.assigned_to && <p className="muted small">{members.find(member => member.id === task.assigned_to)?.name ?? "Assignment unavailable"}</p>}
          {task.cadence && <span className="pill">{task.cadence}</span>}
          {!task.completed_at && <div className="stack">
            {(canEdit || task.assigned_to === actor) && <WorkspaceForm action="complete" view="tasks" family={family} target={task.id}>
              <button className="secondary"><Check size={15} aria-hidden /> Complete</button>
            </WorkspaceForm>}
            {canEdit && <details><summary className="small">Manage task</summary><div className="stack">
              {family && <WorkspaceForm action="assign" view="tasks" family={family} target={task.id}>
                <Assignee members={members} current={task.assigned_to} /><button className="secondary">Save assignment</button>
              </WorkspaceForm>}
              <WorkspaceForm action="delete-task" view="tasks" family={family} target={task.id}>
                <button className="secondary danger">Delete task</button>
              </WorkspaceForm>
            </div></details>}
          </div>}
        </div>;
      })}
    </section>)}</div>
  </>;
}

function Shopping({ lists, family, requested }: { lists: Overview["lists"]; family?: string; requested?: string }) {
  if (!family) return <section className="panel"><h2>Choose a family workspace</h2><p className="muted">Shared shopping lists are available in family workspaces.</p><Link href="/families">Manage families</Link></section>;
  const selected = lists.find(list => list.id === requested) ?? lists[0];
  const href = workspaceHref("shopping", family);
  return <div className="split-view">
    <section className="panel">
      <h2>Active lists</h2>
      <div className="stack">{lists.map(list => <Link key={list.id} href={href + "&list=" + list.id}
        className={"button secondary" + (list.id === selected?.id ? " selected-link" : "")}
        aria-current={list.id === selected?.id ? "page" : undefined}>{list.name}</Link>)}</div>
      <Link href={createWorkspaceHref("shopping", family)} className="button secondary"><Plus size={15} aria-hidden />New list</Link>
    </section>
    {selected ? <section className="panel">
      <div><h2>{selected.name}</h2><p className="muted small">{selected.items.filter(item => !item.purchased_at).length} remaining · {selected.items.filter(item => item.purchased_at).length} purchased</p></div>
      <WorkspaceForm action="item" view="shopping" family={family} list={selected.id} className="inline-form">
        <label>Item<input name="title" required maxLength={120} /></label>
        <label>Quantity<input name="quantity" maxLength={40} /></label><button>Add item</button>
      </WorkspaceForm>
      {selected.items.length === 0 && <p className="muted">This list is empty.</p>}
      {[...selected.items].sort((a, b) => Number(!!a.purchased_at) - Number(!!b.purchased_at)).map(item => <div className="row" key={item.id}>
        <div className="cluster">
          <WorkspaceForm action="purchase" view="shopping" family={family} list={selected.id} target={item.id}>
            <button className="check-button" name="purchased" value={item.purchased_at ? "false" : "true"}
              aria-label={item.purchased_at ? "Mark unpurchased: " + item.label : "Mark purchased: " + item.label}>
              {item.purchased_at ? <Check size={16} aria-hidden /> : <Circle size={16} aria-hidden />}
            </button>
          </WorkspaceForm>
          <div><p className={item.purchased_at ? "line-through muted" : ""}>{item.label}</p>{item.quantity && <p className="muted small">{item.quantity}</p>}</div>
        </div>
        <WorkspaceForm action="remove-item" view="shopping" family={family} list={selected.id} target={item.id}>
          <button className="secondary danger" aria-label={"Remove " + item.label}>Remove</button>
        </WorkspaceForm>
      </div>)}
      <details><summary>Manage list</summary><WorkspaceForm action="archive" view="shopping" family={family} target={selected.id}>
        <button className="secondary">Archive list</button>
      </WorkspaceForm></details>
    </section> : <section className="panel"><h2>No shopping list yet</h2><p className="muted">Create a list to start adding items.</p></section>}
  </div>;
}

function Calendar({ events, family, actor, manager, month }: {
  events: Event[]; family?: string; actor?: string; manager: boolean; month: number;
}) {
  const now = new Date();
  const first = new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth() + month, 1));
  const start = new Date(first);
  start.setUTCDate(start.getUTCDate() - start.getUTCDay());
  const weeks = Array.from({ length: 6 }, (_, row) => Array.from({ length: 7 }, (_, col) =>
    new Date(start.getTime() + (row * 7 + col) * 86_400_000)));
  const href = workspaceHref("calendar", family);
  const monthEvents = events.filter(event => {
    const date = new Date(event.starts_at);
    return date.getUTCMonth() === first.getUTCMonth() && date.getUTCFullYear() === first.getUTCFullYear();
  });
  return <>
    <section className="panel">
      <div className="page-heading">
        <h2>{monthName.format(first)}</h2>
        <nav className="cluster" aria-label="Calendar month">
          {month > 0 && <Link href={href + "&month=" + (month - 1)} className="button secondary" aria-label="Previous month"><ChevronLeft size={16} aria-hidden /></Link>}
          <Link href={href} className="button secondary">Today</Link>
          {month < 2 && <Link href={href + "&month=" + (month + 1)} className="button secondary" aria-label="Next month"><ChevronRight size={16} aria-hidden /></Link>}
        </nav>
      </div>
      <p className="muted small"><span className="pill">Event</span> <span className="pill late">Task deadline</span> · Times in UTC · Upcoming 90 days</p>
      <div className="calendar-wrap"><table className="calendar surface" aria-label={monthName.format(first)}>
        <thead><tr>{["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"].map(day => <th scope="col" key={day}>{day}</th>)}</tr></thead>
        <tbody>{weeks.map(week => <tr key={dayKey(week[0])}>{week.map(date => {
          const key = dayKey(date);
          const outside = date.getUTCMonth() !== first.getUTCMonth();
          const entries = monthEvents.filter(event => dayKey(new Date(event.starts_at)) === key);
          return <td key={key} className={outside ? "outside" : key === dayKey(now) ? "today" : ""}>
            <time dateTime={key}>{date.getUTCDate()}</time>
            {entries.map(event => <a key={event.source + event.id} href={"#entry-" + event.source + event.id}
              title={event.title} className={"entry " + event.source}>{event.title}</a>)}
          </td>;
        })}</tr>)}</tbody>
      </table></div>
    </section>
      <section className="panel"><h2>Agenda</h2>
        {monthEvents.length === 0 && <p className="muted">No upcoming entries this month.</p>}
        {monthEvents.map(event => <div id={"entry-" + event.source + event.id} key={event.source + event.id} className="row">
          <div><p>{event.title}</p><p className="muted small">{eventTime(event)} · {sourceName[event.source]}</p></div>
          {event.source === "event" && (manager || event.owner_id === actor) &&
            <WorkspaceForm action="remove-event" view="calendar" family={family} target={event.id}><button className="secondary danger">Delete</button></WorkspaceForm>}
        </div>)}
      </section>
  </>;
}

function Summary({ overview, scope, members }: { overview: Overview; scope?: Family; members: Member[] }) {
  const open = overview.tasks.filter(task => !task.completed_at);
  const upcoming = overview.events.filter(event => Date.parse(event.starts_at) >= Date.now() ||
    event.starts_at.slice(0, 10) === new Date().toISOString().slice(0, 10));
  const renewals = upcoming.filter(event => ["renewal", "warranty", "maintenance"].includes(event.source));
  const pending = overview.lists.reduce((total, list) => total + list.items.filter(item => !item.purchased_at).length, 0);
  const stats = [
    { label: "Open tasks", count: open.length, icon: ClipboardList, view: "tasks" },
    { label: "Overdue tasks", count: open.filter(task => task.due_at && Date.parse(task.due_at) < Date.now()).length, icon: Circle, view: "tasks" },
    { label: "Upcoming entries", count: upcoming.length, icon: CalendarDays, view: "calendar" },
    ...(scope ? [{ label: "Shopping items left", count: pending, icon: ShoppingCart, view: "shopping" as const }] : []),
  ] as const;
  return <>
    <div className="stats-grid">{stats.map(({ label, count, icon: Icon, view }) => <Link className="metric" key={label} href={workspaceHref(view, scope?.id)}>
      <span><span>{label}</span><strong>{count}</strong></span><span className="icon-tile"><Icon size={17} aria-hidden /></span>
    </Link>)}</div>
    <div className="dashboard-panels">
      <section className="panel">
        <div className="panel-heading"><span className="icon-tile green"><ClipboardList size={17} aria-hidden /></span><h2>Open tasks</h2></div>
        {open.length === 0 && <p className="muted">No open tasks.</p>}
        {open.slice(0, 5).map(task => <div className="row" key={task.id}><span>{task.title}</span>{task.due_at && <small className="muted">{time(task.due_at)}</small>}</div>)}
        <Link href={workspaceHref("tasks", scope?.id)}>View tasks</Link>
      </section>
      <section className="panel">
        <div className="panel-heading"><span className="icon-tile teal"><CalendarDays size={17} aria-hidden /></span><h2>Upcoming events</h2></div>
        {upcoming.length === 0 && <p className="muted">Nothing on the agenda yet.</p>}
        {upcoming.slice(0, 5).map(event => <div className="row" key={event.source + event.id}><span>{event.title}</span><small className="muted">{event.source === "task" || event.source === "event" ? eventTime(event) : event.starts_at.slice(0, 10) + " · " + sourceName[event.source]}</small></div>)}
        <Link href={workspaceHref("calendar", scope?.id)}>Open calendar</Link>
      </section>
      {scope && <section className="panel"><div className="panel-heading"><span className="icon-tile amber"><ShoppingCart size={17} aria-hidden /></span><h2>Shopping lists</h2></div>
        {overview.lists.length ? overview.lists.slice(0, 3).map(list => <div className="row" key={list.id}><span>{list.name}</span><small className="muted">{list.items.filter(item => !item.purchased_at).length} left</small></div>) : <p className="muted">No shopping lists yet.</p>}
        <Link href={workspaceHref("shopping", scope.id)}>Open shopping</Link>
      </section>}
      <section className="panel"><div className="panel-heading"><span className="icon-tile violet"><CalendarDays size={17} aria-hidden /></span><h2>Upcoming renewals</h2></div>
        {renewals.length ? renewals.slice(0, 4).map(item => <div className="row" key={item.source + item.id}><span>{item.title}</span><small className="muted">{item.starts_at.slice(0, 10)}</small></div>) : <p className="muted">No renewals on the agenda.</p>}
        <Link href={recordsHref("reminders", scope?.id)}>Open reminders</Link>
      </section>
      {scope && <section className="panel"><div className="cluster"><UsersRound size={17} aria-hidden /><h2>Family members</h2></div>
        {members.length ? members.slice(0, 5).map(member => <p key={member.id}>{member.name}</p>) : <p className="muted">Member list unavailable.</p>}
        <Link href={"/families?family=" + scope.id}>Manage family</Link>
      </section>}
    </div>
  </>;
}

const headings = {
  overview: ["Overview", "Your tasks, shopping, and schedule in one place."],
  tasks: ["Tasks & Household Chores", "Assign responsibilities, manage recurring tasks, and track what’s done."],
  shopping: ["Shopping Lists", "Keep track of what your household needs and what’s already in the cart."],
  calendar: ["Family Calendar", "See events and task deadlines together."],
} as const;

export default async function Workspace({ searchParams }: {
  searchParams: Promise<{ family?: string; failed?: string; view?: string; list?: string; month?: string; filter?: string; add?: string; created?: string }>;
}) {
  const query = await searchParams;
  const view = query.view && Object.hasOwn(headings, query.view) ? query.view as WorkspaceView : "overview";
  const familiesResponse = await familyRequest("/families");
  if (!familiesResponse?.ok) return <Shell active={view}><section className="panel"><h1>Workspace unavailable</h1><Link href="/">Go to account</Link></section></Shell>;
  const { data: families } = await familiesResponse.json() as { data: Family[] };
  const scope = families.find(item => item.id === query.family);
  const family = scope?.id;
  const [response, membersResponse, session, recordsResponse, profileResponse] = await Promise.all([
    familyRequest("/coordination" + (family ? "?family=" + family : "")),
    family ? familyRequest("/families/" + family + "/members") : null,
    (await authClient(false)).auth.getSession(),
    familyRequest("/reminders/agenda" + (family ? "?target=" + family : "")),
    view === "overview" ? familyRequest("/profile") : null,
  ]);
  const overview = response?.ok ? (await response.json() as { data: Overview }).data : null;
  if (overview && recordsResponse?.ok) {
    const { data } = await recordsResponse.json() as {
      data: { source_type: Event["source"]; source_id: string; title: string; due_on: string }[];
    };
    overview.events = [...overview.events, ...data.map(item => ({
      id: item.source_id, title: item.title, source: item.source_type,
      starts_at: item.due_on + "T00:00:00Z", ends_at: item.due_on + "T00:00:00Z", owner_id: null,
    }))].sort((a, b) => Date.parse(a.starts_at) - Date.parse(b.starts_at));
  }
  const members: Member[] = membersResponse?.ok ? (await membersResponse.json()).data : [];
  const actor = session.data.session?.user.id;
  const profileName = profileResponse?.ok ? (await profileResponse.json()).data.displayName as string : "";
  const manager = scope?.role === "owner" || scope?.role === "admin";
  const month = query.month === "1" ? 1 : query.month === "2" ? 2 : 0;
  const canCreate = !!overview && (!query.family || !!scope);
  const adding = query.add === "1" && canCreate && view !== "overview" && (view !== "shopping" || !!family);
  const topAction = !canCreate || adding ? null
    : view === "calendar" ? "Add event" : view === "tasks" ? "Add task" : view === "shopping" && family ? "Create list" : null;
  const creationNotice = query.created === "task" ? "Task added." : query.created === "event" ? "Event added." : query.created === "list" ? "Shopping list created." : null;

  return <Shell active={view} family={scope} families={families} action={topAction && view !== "overview" && <Link className="button" href={createWorkspaceHref(view, family)}><Plus size={16} aria-hidden />{topAction}</Link>}>
    {family && <RefreshWorkspace family={family} />}
    <div className={"page-heading" + (view === "overview" ? " dashboard-greeting" : "")}>
      <div><h1>{view === "overview" && profileName ? "Hello, " + profileName : headings[view][0]}</h1>
      <p className="muted">{view === "overview" ? scope?.name ?? "Personal workspace" : headings[view][1]}</p></div>
      {view === "overview" && canCreate && <div className="cluster">
        <Link href={createWorkspaceHref("tasks", family)} className="button"><Plus size={16} aria-hidden />Add task</Link>
        <Link href={createWorkspaceHref("calendar", family)} className="button secondary"><Plus size={16} aria-hidden />Add event</Link>
      </div>}
    </div>
    {query.family && !family && <p role="status" className="notice">That family workspace is unavailable.</p>}
    {creationNotice && <p role="status" className="notice">{creationNotice}</p>}
    {adding && <CreateItem view={view} family={family} members={members} failed={query.failed} month={month} />}
    {query.failed && !adding && <p role="alert" className="notice error">Could not save the change. Check access and the entered values.</p>}
    {!overview ? <section className="panel"><p role="status">Workspace data is temporarily unavailable.</p><Link href={workspaceHref(view, family)}>Reload workspace</Link></section> : <>
      {view === "overview" && <Summary overview={overview} scope={scope} members={members} />}
      {view === "tasks" && <TaskBoard tasks={overview.tasks} members={members} family={family} actor={actor} manager={manager} filter={query.filter} />}
      {view === "shopping" && <Shopping lists={overview.lists} family={family} requested={query.list} />}
      {view === "calendar" && <Calendar events={overview.events} family={family} actor={actor} manager={manager} month={month} />}
    </>}
  </Shell>;
}
