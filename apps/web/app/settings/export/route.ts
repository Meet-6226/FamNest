import { familyRequest } from "../../families/request";

export async function GET() {
  const response = await familyRequest("/profile/export");
  if (!response?.ok) return new Response("Could not export account data.", { status: response?.status ?? 401 });
  return new Response(response.body, { headers: {
    "Content-Type": "application/json",
    "Content-Disposition": 'attachment; filename="famnest-personal-data.json"',
    "Cache-Control": "private, no-store",
  }});
}
