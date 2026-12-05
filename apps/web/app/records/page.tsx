import Link from "next/link";
import type { ReactNode } from "react";
import { Archive, Bell, CalendarClock, FileText, HeartPulse, Plus, ShieldCheck } from "lucide-react";
import { familyRequest } from "../families/request";
import { Shell, recordsHref, type Family, type RecordsView } from "../ui/shell";
import { updateRecord } from "./actions";

type Asset = {
  id: string; name: string; category?: string; model?: string; purchased_on?: string; warranty_until?: string;
  maintenance_on?: string; services: { id: string; serviced_on: string; notes: string }[];
};
type RecordItem = {
  id: string; title: string; kind: "document" | "health" | "appointment"; category?: string; notes?: string;
  occurrence_on?: string; due_on?: string; owned: boolean; has_file: boolean;
  grants: { family: string; recipient: string; name: string }[];
};
type Notice = { id: string; title: string; source_type: string; due_on: string; read_at: string | null };
type Member = { id: string; name: string };
type Context = { view: RecordsView; family?: string };

const descriptions = {
  assets: ["Household Assets & Warranties", "Track household equipment, warranty dates, and maintenance."],
  documents: ["Document Vault", "Organize important documents and choose who can see them."],
  health: ["Health Records", "Keep health records and personal appointments organized."],
  reminders: ["Reminders", "Review upcoming renewals, appointments, and household maintenance."],
} as const;
const noticeText: Record<string, string> = {
  failed: "That change could not be saved. Check the entered values and your access.",
  "file-size": "Choose a file up to 5 MB.",
  "file-type": "Choose a readable PDF, JPEG, or PNG file.",
  "file-conflict": "This record already has a file, an upload is in progress, or the storage quota is full.",
  "file-unavailable": "No downloadable attachment is available.",
};
const sourceLabels: Record<string, string> = {
  "task-assignment": "Task assigned", renewal: "Document renewal", appointment: "Appointment", warranty: "Warranty expiry", maintenance: "Maintenance",
};
const isoDay = (day: string) => new Intl.DateTimeFormat("en", { dateStyle: "medium", timeZone: "UTC" }).format(new Date(day + "T00:00:00Z"));

function RecordForm({ context, action, id, children, className }: {
  context: Context; action: string; id?: string; children: ReactNode; className?: string;
}) {
  return <form action={updateRecord} className={className}>
    <input type="hidden" name="view" value={context.view} />
    <input type="hidden" name="action" value={action} />
    {context.family && <input type="hidden" name="family" value={context.family} />}
    {id && <input type="hidden" name="id" value={id} />}
    {children}
  </form>;
}

function FileControls({ context, id, enabled, upload, download }: {
  context: Context; id: string; enabled: boolean; upload: boolean; download: boolean;
}) {
  if (!enabled) return <p className="muted small">Private attachments are unavailable until server storage is configured.</p>;
  return <div className="stack">
    {upload && <RecordForm context={context} action="file-upload" id={id}>
      <label>{context.view === "assets" ? "Invoice" : "Attachment"}<input name="file" type="file" required accept="application/pdf,image/jpeg,image/png" /></label>
      <p className="muted small">PDF, JPEG, or PNG. Up to 5 MB.</p>
      <button className="secondary">Upload file</button>
    </RecordForm>}
    {download && <RecordForm context={context} action="file-download" id={id}><button className="secondary">Download {context.view === "assets" ? "invoice" : "attachment"}</button></RecordForm>}
  </div>;
}

function AssetFields({ asset }: { asset?: Asset }) {
  return <>
    <label>Name<input name="name" required maxLength={120} defaultValue={asset?.name} /></label>
    <label>Category<input name="category" maxLength={60} defaultValue={asset?.category} /></label>
    <label>Model<input name="model" maxLength={120} defaultValue={asset?.model} /></label>
    <label>Purchased on<input type="date" name="purchasedOn" defaultValue={asset?.purchased_on} /></label>
    <label>Warranty expires<input type="date" name="warrantyUntil" defaultValue={asset?.warranty_until} /></label>
    <label>Next maintenance<input type="date" name="maintenanceOn" defaultValue={asset?.maintenance_on} /></label>
  </>;
}

function AssetView({ context, assets, selected, admin, storage, adding }: {
  context: Context; assets: Asset[]; selected?: string; admin: boolean; storage: boolean; adding: boolean;
}) {
  if (!context.family) return <section className="panel"><h2>Choose a family workspace</h2><p className="muted">Household assets are shared with family members.</p><Link href="/families">Manage families</Link></section>;
  const active = assets.find(item => item.id === selected);
  const href = recordsHref("assets", context.family);
  const today = new Date().toISOString().slice(0, 10);
  const soon = new Date(Date.now() + 30 * 86400000).toISOString().slice(0, 10);
  const totals = [
    ["Total assets", assets.length], ["Active warranties", assets.filter(a => a.warranty_until && a.warranty_until >= today).length],
    ["Expiring within 30 days", assets.filter(a => a.warranty_until && a.warranty_until >= today && a.warranty_until <= soon).length],
    ["Upcoming maintenance", assets.filter(a => a.maintenance_on && a.maintenance_on >= today).length],
  ] as const;
  return <>
    <div className="stats-grid">{totals.map(([label, value]) => <div className="metric" key={label}><span><span>{label}</span><strong>{value}</strong></span><span className="icon-tile blue"><Archive size={17} aria-hidden /></span></div>)}</div>
    <div className="split-view records-split">
      <section className="stack">
        {admin && <details className="panel" id="add-record" open={adding || undefined}><summary>Add asset</summary>
          <RecordForm context={context} action="asset-create"><AssetFields /><button><Plus size={16} aria-hidden /> Save asset</button></RecordForm>
        </details>}
        {assets.length === 0 && <p className="panel muted">No household assets yet.</p>}
        <div className="records-grid">{assets.map(item => <Link className="surface record-card" key={item.id}
          aria-current={active?.id === item.id ? "page" : undefined} href={href + "&id=" + item.id}>
          <span className="cluster"><span className="icon-tile blue"><Archive size={17} aria-hidden /></span><strong>{item.name}</strong></span>
          {item.category && <span className="muted small">{item.category}</span>}
          {item.warranty_until && <span className={"pill" + (item.warranty_until < today ? " late" : "")}>{item.warranty_until < today ? "Expired" : "Warranty"} · {isoDay(item.warranty_until)}</span>}
        </Link>)}</div>
      </section>
      {active ? <section className="panel record-details">
        <h2>{active.name}</h2>
        <dl className="stack">
          {active.model && <div className="row"><dt>Model</dt><dd>{active.model}</dd></div>}
          {active.purchased_on && <div className="row"><dt>Purchased</dt><dd>{isoDay(active.purchased_on)}</dd></div>}
          {active.warranty_until && <div className="row"><dt>Warranty expires</dt><dd>{isoDay(active.warranty_until)}</dd></div>}
          {active.maintenance_on && <div className="row"><dt>Next maintenance</dt><dd>{isoDay(active.maintenance_on)}</dd></div>}
        </dl>
        <FileControls context={context} id={active.id} enabled={storage} upload={admin} download />
        <h3>Service history</h3>
        {active.services.length === 0 && <p className="muted small">No service records yet.</p>}
        {active.services.map(service => <p key={service.id} className="row"><span>{service.notes}</span><small>{isoDay(service.serviced_on)}</small></p>)}
        {admin && <>
          <details><summary>Log service</summary><RecordForm context={context} action="asset-service" id={active.id}>
            <label>Service date<input type="date" name="servicedOn" required /></label><label>Notes<textarea name="notes" required maxLength={1000} /></label><button>Save service record</button>
          </RecordForm></details>
          <details><summary>Edit asset</summary><RecordForm context={context} action="asset-update" id={active.id}><AssetFields asset={active} /><button>Save changes</button></RecordForm></details>
          <details><summary>Remove asset</summary><RecordForm context={context} action="asset-delete" id={active.id}><button className="secondary danger">Permanently remove asset</button></RecordForm></details>
        </>}
      </section> : <section className="panel"><h2>Asset details</h2><p className="muted">Select an asset to see its warranty and service history.</p></section>}
    </div>
  </>;
}

function VaultFields({ record, documents }: { record?: RecordItem; documents: boolean }) {
  return <>
    {!documents && !record && <label>Type<select name="kind"><option value="health">Health record</option><option value="appointment">Appointment</option></select></label>}
    <label>Title<input name="title" required maxLength={120} defaultValue={record?.title} /></label>
    <label>Category<input name="category" maxLength={60} defaultValue={record?.category} /></label>
    {!documents && <label>Record or appointment date<input type="date" name="occurrenceOn" required={record?.kind === "appointment"} defaultValue={record?.occurrence_on} /></label>}
    {documents && <label>Renewal date<input type="date" name="dueOn" defaultValue={record?.due_on} /></label>}
    <label>Notes<textarea name="notes" maxLength={2000} defaultValue={record?.notes} /></label>
  </>;
}

function VaultView({ context, records, selected, members, query, storage, adding, audience, category }: {
  context: Context; records: RecordItem[]; selected?: string; members: Member[]; query?: string; storage: boolean; adding: boolean; audience?: string; category?: string;
}) {
  const active = records.find(item => item.id === selected);
  const documents = context.view === "documents";
  const href = recordsHref(context.view, context.family);
  const Icon = documents ? FileText : HeartPulse;
  const categories = [...new Set(records.flatMap(item => item.category ? [item.category] : []))].sort();
  const displayed = records.filter(item =>
    (audience === "mine" ? item.owned : audience === "shared" ? !item.owned : true) &&
    (!category || item.category === category));
  const filterHref = (nextAudience?: string, nextCategory?: string) => href +
    (query ? "&query=" + encodeURIComponent(query) : "") +
    (nextAudience ? "&audience=" + nextAudience : "") +
    (nextCategory ? "&category=" + encodeURIComponent(nextCategory) : "");
  return <div className="split-view records-split">
    <section className="stack">
      <form className="inline-form" action="/records" method="get">
        <input type="hidden" name="view" value={context.view} />
        {context.family && <input type="hidden" name="family" value={context.family} />}
        <label>Find by title<input name="query" defaultValue={query} maxLength={120} /></label><button className="secondary">Search</button>
      </form>
      <details className="panel" id="add-record" open={adding || undefined}><summary>{documents ? "Add document" : "Add record or appointment"}</summary>
        <RecordForm context={context} action="vault-create"><VaultFields documents={documents} /><button>Save record</button></RecordForm>
      </details>
      <nav className="segmented-links" aria-label="Record ownership">
        {[[undefined, "All records"], ["mine", "Mine"], ["shared", "Shared with me"]].map(([value, label]) =>
          <Link key={label} href={filterHref(value, category)} aria-current={audience === value ? "page" : undefined}>{label}</Link>)}
      </nav>
      {categories.length > 0 && <nav className="cluster record-categories" aria-label="Record categories">
        <Link className="pill" href={filterHref(audience)} aria-current={!category ? "page" : undefined}>All categories</Link>
        {categories.map(value => <Link key={value} className="pill" href={filterHref(audience, value)} aria-current={category === value ? "page" : undefined}>{value}</Link>)}
      </nav>}
      {displayed.length === 0 && <p className="panel muted">{query || audience || category ? "No records match these filters." : "No records yet."}</p>}
      <div className="records-grid">{displayed.map(item => <Link className="surface record-card" key={item.id}
        aria-current={active?.id === item.id ? "page" : undefined} href={filterHref(audience, category) + "&id=" + item.id}>
        <span className="cluster"><span className={"icon-tile " + (documents ? "violet" : "rose")}><Icon size={17} aria-hidden /></span><strong>{item.title}</strong></span>
        <span className="pill">{item.owned ? item.grants.length ? "Shared by you" : "Private" : "Shared with you"}</span>
        {(item.category || item.kind === "appointment") && <span className="muted small">{item.category || "Appointment"}</span>}
      </Link>)}</div>
    </section>
    {active ? <section className="panel record-details">
      <h2>{active.title}</h2>
      {active.notes && <p className="whitespace-pre-wrap">{active.notes}</p>}
      {active.occurrence_on && <p className="muted">Date · {isoDay(active.occurrence_on)}</p>}
      {active.due_on && <p className="muted">Renewal · {isoDay(active.due_on)}</p>}
      {active.kind !== "appointment" && <FileControls context={context} id={active.id} enabled={storage}
        upload={active.owned && !active.has_file} download={active.has_file} />}
      {active.owned && <>
        {active.kind !== "appointment" && <details><summary>Sharing permissions</summary>
          <div className="stack">
            {context.family && members.length ? <RecordForm context={context} action="grant" id={active.id}>
              <input type="hidden" name="grantFamily" value={context.family} />
              <label>Share with<select name="recipient" required><option value="">Choose a family member</option>{members.map(member =>
                <option key={member.id} value={member.id}>{member.name}</option>)}</select></label><button>Grant read access</button>
            </RecordForm> : <p className="muted small">Select a family with another member to grant access.</p>}
            {active.grants.map(grant => <RecordForm key={grant.family + grant.recipient} context={context} action="revoke" id={active.id} className="inline-form">
              <input type="hidden" name="grantFamily" value={grant.family} /><input type="hidden" name="recipient" value={grant.recipient} />
              <span>{grant.name}</span><button className="secondary danger">Revoke access</button>
            </RecordForm>)}
          </div>
        </details>}
        <details><summary>Edit record</summary><RecordForm context={context} action="vault-update" id={active.id}>
          <VaultFields record={active} documents={documents} /><button>Save changes</button>
        </RecordForm></details>
        <details><summary>Delete record</summary><RecordForm context={context} action="vault-delete" id={active.id}><button className="secondary danger">Permanently delete record</button></RecordForm></details>
      </>}
    </section> : <section className="panel"><h2>Record details</h2><p className="muted">Select a record to see its details and available actions.</p></section>}
  </div>;
}

function Reminders({ context, inbox, pushEnabled, unread }: { context: Context; inbox: Notice[]; pushEnabled: boolean; unread: boolean }) {
  const href = recordsHref("reminders", context.family);
  const displayed = unread ? inbox.filter(item => !item.read_at) : inbox;
  return <div className="split-view">
    <section className="panel"><h2>Preferences</h2><RecordForm context={context} action="preferences">
      <label className="cluster"><input name="enabled" type="checkbox" defaultChecked={pushEnabled} style={{ width: "auto", minHeight: 0 }} /> Mobile push notifications</label>
      <button>Save preferences</button>
    </RecordForm></section>
    <section className="panel"><div className="page-heading"><h2>Inbox</h2>
      {inbox.some(item => !item.read_at) && <RecordForm context={context} action="read-all"><button className="secondary">Mark all as read</button></RecordForm>}
    </div>
      <nav className="segmented-links" aria-label="Reminder status">
        <Link href={href} aria-current={!unread ? "page" : undefined}>All reminders</Link>
        <Link href={href + "&unread=1"} aria-current={unread ? "page" : undefined}>Unread</Link>
      </nav>
      {displayed.length === 0 && <p className="muted">{unread ? "You’re all caught up." : "No reminders yet."}</p>}
      {displayed.map(item => <div className="row" key={item.id}>
        <div><strong>{item.title}</strong><p className="muted small"><span className="pill">{sourceLabels[item.source_type] ?? "Reminder"}</span> · {isoDay(item.due_on)}</p></div>
        {!item.read_at && <RecordForm context={context} action="read" id={item.id}><button className="secondary">Mark as read</button></RecordForm>}
      </div>)}
    </section>
  </div>;
}

export default async function RecordsPage({ searchParams }: {
  searchParams: Promise<{ view?: string; family?: string; id?: string; query?: string; notice?: string; add?: string; audience?: string; category?: string; unread?: string }>;
}) {
  const params = await searchParams;
  const view = params.view && Object.hasOwn(descriptions, params.view) ? params.view as RecordsView : "documents";
  const familyResult = await familyRequest("/families");
  if (!familyResult?.ok) return <Shell active={view}><section className="panel"><h1>Records unavailable</h1><Link href="/">Go to account</Link></section></Shell>;
  const { data: families }: { data: Family[] } = await familyResult.json();
  const scope = families.find(family => family.id === params.family);
  const context = { view, family: scope?.id };
  const manager = scope?.role === "owner" || scope?.role === "admin";
  const search = params.query?.slice(0, 120) ?? "";
  const lookup = (kind: string) => familyRequest("/vault?" + new URLSearchParams({ kind, query: search }));
  const [feature, appointments, memberResult, storageResult] = await Promise.all([
    view === "assets" ? scope ? familyRequest("/assets?workspace=" + scope.id) : null
      : view === "reminders" ? familyRequest("/reminders") : lookup(view === "documents" ? "document" : "health"),
    view === "health" ? lookup("appointment") : null,
    scope && (view === "documents" || view === "health") ? familyRequest("/families/" + scope.id + "/members") : null,
    view !== "reminders" ? familyRequest("/private-files/status") : null,
  ]);
  const data = feature?.ok ? (await feature.json()).data : null;
  const extra = appointments?.ok ? (await appointments.json()).data as RecordItem[] : [];
  const storage = storageResult?.ok ? (await storageResult.json()).data.enabled === true : false;
  const members = memberResult?.ok ? (await memberResult.json()).data as Member[] : [];
  const notices = params.notice && Object.hasOwn(noticeText, params.notice) ? noticeText[params.notice] : null;
  const account = view === "documents" || view === "health" ? await familyRequest("/profile") : null;
  const user = account?.ok ? (await account.json()).data.id : null;

  const action = view === "assets" && manager ? "Add asset" : view === "documents" ? "Add document" : view === "health" ? "Add record" : null;
  const adding = params.add === "1";
  const audience = params.audience === "mine" || params.audience === "shared" ? params.audience : undefined;
  return <Shell active={view} family={scope} families={families} action={action &&
    <Link className="button" href={recordsHref(view, scope?.id) + "&add=1#add-record"}><Plus size={16} aria-hidden />{action}</Link>}>
    <div className="page-heading"><div><h1>{descriptions[view][0]}</h1><p className="muted">{descriptions[view][1]}</p></div>
      {(view === "documents" || view === "health") && <span className="pill cluster"><ShieldCheck size={15} aria-hidden /> Private by default</span>}
      {view === "reminders" && <span className="icon-tile"><Bell size={17} aria-hidden /></span>}
      {view === "assets" && <CalendarClock size={22} aria-hidden />}
    </div>
    {notices && <p role="alert" className="notice error">{notices}</p>}
    {!data && !(view === "assets" && !scope) ? <p role="status" className="notice">Could not load this section. <Link href={recordsHref(view, scope?.id)}>Try again</Link>.</p> : <>
      {view === "assets" && <AssetView context={context} assets={data ?? []} selected={params.id} admin={manager} storage={storage} adding={adding} />}
      {view === "reminders" && <Reminders context={context} inbox={data.inbox} pushEnabled={data.pushEnabled} unread={params.unread === "1"} />}
      {(view === "documents" || view === "health") && <VaultView context={context} records={[...data, ...extra]} selected={params.id}
        members={members.filter(member => member.id !== user)} query={search} storage={storage} adding={adding} audience={audience} category={params.category} />}
    </>}
  </Shell>;
}
