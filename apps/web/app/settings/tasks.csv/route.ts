import { familyRequest } from "../../families/request";

type ExportTask = { title: string; due_at: string | null; completed_at: string | null; cadence: string | null };

function csv(value: string | null) {
  const raw = value ?? "";
  const safe = /^[\s\x00-\x1f]*[=+\-@]/.test(raw) ? "'" + raw : raw;
  return '"' + safe.replaceAll('"', '""') + '"';
}

export async function GET() {
  const response = await familyRequest("/profile/export");
  if (!response?.ok) return new Response("Could not export account data.", { status: response?.status ?? 401 });
  const data = await response.json() as { personalTasks: ExportTask[] };
  const rows = data.personalTasks.map(task => [task.title, task.due_at, task.completed_at, task.cadence].map(csv).join(","));
  return new Response(["Title,Due,Completed,Recurrence", ...rows].join("\r\n") + "\r\n", { headers: {
    "Content-Type": "text/csv; charset=utf-8",
    "Content-Disposition": 'attachment; filename="famnest-personal-tasks.csv"',
    "Cache-Control": "private, no-store",
  }});
}
