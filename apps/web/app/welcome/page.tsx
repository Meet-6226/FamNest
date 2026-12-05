import Link from "next/link";
import { Archive, ArrowRight, CalendarDays, CheckSquare, FolderLock, HeartPulse, ShieldCheck, ShoppingCart, UsersRound } from "lucide-react";
import { Brand } from "../ui/shell";
import { ThemeControl } from "../ui/theme";

const features = [
  { name: "Document Vault", icon: FolderLock, tone: "violet", detail: "Store important files and choose exactly who can read them." },
  { name: "Health Records", icon: HeartPulse, tone: "rose", detail: "Keep health records and personal appointments together." },
  { name: "Household Assets", icon: Archive, tone: "blue", detail: "Find warranty dates, service history, and invoices in one place." },
  { name: "Tasks & Chores", icon: CheckSquare, tone: "green", detail: "Assign household tasks and keep recurring work on track." },
  { name: "Shopping Lists", icon: ShoppingCart, tone: "amber", detail: "Shop from shared lists and check off items as you go." },
  { name: "Calendar & Reminders", icon: CalendarDays, tone: "teal", detail: "See what is coming up across your personal and family workspaces." },
];

export const metadata = { title: "FamNest | Organize your household" };

export default function Welcome() {
  return <div className="landing">
    <header className="landing-nav">
      <Link href="/welcome" aria-label="FamNest home"><Brand /></Link>
      <nav className="cluster" aria-label="Public navigation">
        <a href="#features">Features</a><a href="#how-it-works">How it works</a>
      </nav>
      <div className="cluster"><ThemeControl /><Link href="/" className="button secondary">Sign in</Link></div>
    </header>
    <main className="landing-main">
      <section className="landing-hero">
        <div className="stack">
          <h1>Everything your family needs, in one place.</h1>
          <p className="muted">Plan the week, share everyday responsibilities, and keep important records close.</p>
          <div className="cluster">
            <Link href="/?mode=register" className="button">Get started <ArrowRight size={16} aria-hidden /></Link>
            <a href="#features" className="button secondary">Explore features</a>
          </div>
        </div>
        <div className="landing-preview" aria-label="Explore FamNest features">
          {features.map(({ name, icon: Icon, tone }) => <a href="#features" className="surface record-card" key={name}>
            <span className={"icon-tile " + tone}><Icon size={18} aria-hidden /></span><strong>{name}</strong>
          </a>)}
        </div>
      </section>
      <section className="landing-section" id="features">
        <h2>Six spaces for everyday family life</h2>
        <div className="landing-grid">
          {features.map(({ name, icon: Icon, tone, detail }) => <article key={name} className="panel">
            <span className={"icon-tile " + tone}><Icon size={19} aria-hidden /></span>
            <h3>{name}</h3><p className="muted">{detail}</p>
          </article>)}
        </div>
      </section>
      <section className="landing-section" id="how-it-works">
        <h2>How FamNest works</h2>
        <div className="landing-grid">
          {[
            ["Create a workspace", "Start with your personal space or create a family."],
            ["Invite your household", "Share an invite with the people you coordinate with."],
            ["Plan together", "Assign tasks, update lists, and keep an eye on upcoming dates."],
          ].map(([name, detail]) => <div className="panel" key={name}><UsersRound size={19} aria-hidden /><h3>{name}</h3><p className="muted">{detail}</p></div>)}
        </div>
      </section>
      <section className="landing-privacy">
        <ShieldCheck size={32} aria-hidden />
        <div><h2>Private by default</h2><p>Personal documents and health records stay in your control. You choose which records to share.</p></div>
        <Link href="/?mode=register" className="button">Create your FamNest space</Link>
      </section>
    </main>
    <footer className="landing-nav"><Brand /><div className="cluster"><a href="#features">Features</a><Link href="/">Sign in</Link></div></footer>
  </div>;
}
