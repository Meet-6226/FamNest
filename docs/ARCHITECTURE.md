# System architecture · proposed

```mermaid
flowchart LR
 W[Next.js web] --> A[Supabase Auth]
 M[Flutter] --> A
 W -->|Bearer JWT| E[Express REST API]
 M -->|Bearer JWT| E
 E -->|user token and RLS| D[(Supabase PostgreSQL)]
 E -->|authorized object operation| S[Private Supabase Storage]
 D --> R[Supabase Realtime]
 R -->|authorized invalidation| W
 R -->|authorized invalidation| M
 C[Supabase Cron] -->|authenticated wake-up| E
 E -->|claim durable jobs| D
 E --> F[Firebase Cloud Messaging]
 F --> M
```

Use one modular Express/TypeScript application. Each module owns validation, business rules and queries. Web uses React, Tailwind, shadcn/ui, Lucide, TanStack Query, React Hook Form and Zod. Mobile uses Riverpod, GoRouter, Dio, secure storage and Firebase Messaging. Share TypeScript validation between web and API. Publish OpenAPI examples and run the same contract fixtures against Dart decoding.

## Request and privilege boundaries

Clients obtain identity from Supabase Auth. Express verifies the access token, resolves the actor and loads current membership for the requested action. SQL migrations own constraints, functions, privileges and RLS. User-scoped reads use the verified JWT. For sensitive writes, expose narrow database commands to an API-only role, derive actor from verified identity in Express, check membership and ownership again within the transaction, and deny public execution. This closes the direct Data API write path. Prisma uses a dedicated limited server role for explicitly authorized operations. Introspect migrations and check drift in CI.

Keep files in a private bucket. Authorize metadata first, then sign the exact object. A shared record points to one stored file. Failed uploads use durable cleanup state. See [security](SECURITY.md).

## Synchronization and scheduling

Publish minimal family-scoped change signals for shopping, chores and membership. Recipient-only channels serve inbox updates. Authorize channel reads using active membership or recipient identity, rotate family channels on removal, and discard stale client caches on workspace or session changes. Re-fetch through Express on reconnect, app focus and invalidation. Never include record content in signals.

Derive the calendar by combining authorized source queries over a bounded interval. Return source type, ID and occurrence date so edits route back to the original module. A date-only warranty stays on the printed calendar date in every time zone. Resolve a user's chosen local notification time using their IANA zone when scheduling.

Cron invokes a bounded worker endpoint in Express. PostgreSQL stores due times, leases and attempt counts. A cold start can delay a tick. Subsequent ticks claim overdue work and recover expired leases. Use a lightweight Edge Function only if measured wake-up constraints justify moving dispatch. See [delivery invariants](DATABASE.md).
