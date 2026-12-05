import Link from "next/link";
import type { ReactNode } from "react";
import { ThemeControl } from "./theme";
import { Archive, Bell, Plus, FolderLock, HeartPulse, CalendarDays, CheckSquare, ChevronDown, House, LayoutGrid, Settings, ShoppingCart, UsersRound } from "lucide-react";

export type Family = { id: string; name: string; role: string };
export type RecordsView = "assets" | "documents" | "health" | "reminders";
export type WorkspaceView = "overview" | "tasks" | "shopping" | "calendar";

export function workspaceHref(view: WorkspaceView, family?: string) {
  const params = new URLSearchParams();
  if (family) params.set("family", family);
  if (view !== "overview") params.set("view", view);
  return "/workspace" + (params.size ? "?" + params.toString() : "");
}

export function createWorkspaceHref(view: "tasks" | "calendar" | "shopping", family?: string) {
  return workspaceHref(view, family) + "&add=1#workspace-create";
}

export function Brand() {
  return <span className="brand"><span className="brand-mark"><House size={17} aria-hidden /></span>FamNest</span>;
}

const destinations = [
  { id: "overview", label: "Overview", icon: LayoutGrid },
  { id: "families", label: "My Family", icon: UsersRound },
  { id: "tasks", label: "Tasks & Chores", icon: CheckSquare },
  { id: "shopping", label: "Shopping Lists", icon: ShoppingCart },
  { id: "calendar", label: "Family Calendar", icon: CalendarDays },
] as const;

const recordDestinations = [
  { id: "documents", label: "Document Vault", icon: FolderLock },
  { id: "health", label: "Health Records", icon: HeartPulse },
  { id: "assets", label: "Household Assets", icon: Archive },
  { id: "reminders", label: "Reminders", icon: Bell },
] as const;

export function recordsHref(view: RecordsView, family?: string) {
  return "/records?view=" + view + (family ? "&family=" + family : "");
}

export function Shell({ active, family, families = [], children, action }: {
  active: WorkspaceView | RecordsView | "families" | "settings";
  family?: Family;
  families?: Family[];
  children: ReactNode;
  action?: ReactNode;
}) {
  const label = [...destinations, ...recordDestinations].find(item => item.id === active)?.label ?? "Settings";
  const workspace = family?.name ?? "Personal workspace";
  const switchHref = (id?: string) => {
    const record = recordDestinations.find(item => item.id === active);
    if (record) return recordsHref(record.id, id);
    const view = destinations.find(item => item.id === active)?.id;
    return workspaceHref(!view || view === "families" ? "overview" : view, id);
  };
  return <div className="app-shell">
    <aside className="sidebar">
      <Link href={workspaceHref("overview", family?.id)} aria-label="FamNest overview"><Brand /></Link>
      <details className="workspace-switch">
        <summary>
          <span className="workspace-avatar">{workspace.slice(0, 1).toUpperCase()}</span>
          <span className="workspace-name"><strong>{workspace}</strong><small>{family ? family.role : "Just you"}</small></span>
          <ChevronDown size={15} aria-hidden />
        </summary>
        <div className="workspace-menu">
          <Link href={switchHref()}>Personal workspace</Link>
          {families.map(item => <Link key={item.id} href={switchHref(item.id)}>{item.name}</Link>)}
          <Link href="/families">Manage families</Link>
        </div>
      </details>
      <nav className="side-nav" aria-label="Main navigation">
        {destinations.map(({ id, icon: Icon, label: name }) => <Link
          key={id}
          href={id === "families" ? "/families" + (family ? "?family=" + family.id : "") : workspaceHref(id, family?.id)}
          aria-current={active === id ? "page" : undefined}
        ><Icon size={17} aria-hidden /><span>{name}</span></Link>)}
      </nav>
      <p className="sidebar-label">Records and reminders</p>
      <nav className="side-nav records-nav" aria-label="Records and reminders">
        {recordDestinations.map(({ id, icon: Icon, label: name }) => <Link key={id}
          href={recordsHref(id, family?.id)} aria-current={active === id ? "page" : undefined}>
          <Icon size={17} aria-hidden /><span>{name}</span>
        </Link>)}
      </nav>
      <nav className="side-nav side-footer" aria-label="Account navigation">
        <Link href="/" aria-current={active === "settings" ? "page" : undefined}><Settings size={17} aria-hidden /><span>Settings</span></Link>
      </nav>
    </aside>
    <div className="app-body">
      <header className="topbar">
        <div className="breadcrumb"><span>{workspace}</span><span aria-hidden>/</span><strong>{label}</strong></div>
        <div className="cluster topbar-actions">
          {action ?? <details className="quick-add">
            <summary className="button"><Plus size={16} aria-hidden />Quick add</summary>
            <div className="workspace-menu">
              <Link href={createWorkspaceHref("tasks", family?.id)}>Add task</Link>
              <Link href={createWorkspaceHref("calendar", family?.id)}>Add event</Link>
              {family && <Link href={createWorkspaceHref("shopping", family.id)}>Create shopping list</Link>}
              <Link href={recordsHref("documents", family?.id) + "&add=1#add-record"}>Add document</Link>
              <Link href={recordsHref("health", family?.id) + "&add=1#add-record"}>Add health record</Link>
            </div>
          </details>}
          <Link className="button secondary icon-button" href={recordsHref("reminders", family?.id)} aria-label="Reminders"><Bell size={16} aria-hidden /></Link>
          <ThemeControl />
        </div>
      </header>
      <main className="app-main">{children}</main>
    </div>
  </div>;
}
