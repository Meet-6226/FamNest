# Delivery milestones and release evidence

Phase 0 ends at architecture review. Each subsequent phase delivers a vertical slice with migrations, API, client interaction, denial tests and updated documentation. Tag a milestone only after its normal entry point works against the hosted Supabase development project.

| Phase | Deliverable | Evidence required to advance |
|---|---|---|
| 1 · Foundation | Monorepo, Next.js, Express, the hosted Supabase development project and Flutter shell. Profile and Auth on both clients. | Clean migration replay and Prisma drift check. Register, verify, recover, sign in and restore a session. Expired tokens fail. Logout clears credentials. |
| 2 · Family | Multiple workspaces, invitations, transfer, roles, initial dashboard | Race two acceptances. Exercise expired, cancelled and wrong-account invites. Isolate two families, including after removal. |
| 3 · Daily coordination | Personal and family tasks, recurrence, lists, manual calendar and Realtime | Assign on web, complete on Flutter. Reconnect during shopping edits. Test version conflict, month-end recurrence, DST and duplicate completion. |
| 4 · Assets | Appliance, warranty terms, invoice, maintenance and projected calendar | Enter different coverage periods for two appliances. Edit one expiry and see exactly one updated calendar entry. Validate shared attachment access. |
| 5 · Vault and health | Upload pipeline, document audiences, health records and appointments | Exercise read, preview, search, signed download and revocation with ordinary and admin accounts. Test concurrent quota reservation, truncated upload and orphan cleanup. |
| 6 · Notifications | Cron, durable inbox, preferences, FCM and token lifecycle | Restart mid-delivery, retry a transient failure, retire invalid device tokens. Verify muted recipients, revoked access and delivery uniqueness. |
| 7 · Mobile parity | Finish native navigation, camera/files, accessibility and deep links | Flutter widget/integration tests plus Android device run for background push, offline recovery, camera permissions and logout. |
| 8 · Release rehearsal | CI, free demo deployment, Android test APK and recovery drill | Run full scenario below, restore backup in isolation, inspect logs for leaks, record known restrictions and update README/screenshots. |
| 9 · Later | Consider OCR, exports, rotation, localization and offline work | Choose from observed household needs after pilot review. |

## Two-client acceptance exercise

1. A registers on web and creates a family. B opens A's invitation and joins on Flutter.
2. A assigns B a chore. Record inbox creation and Android push result separately. B completes it. A sees the completion without manual refresh.
3. Each adds or purchases a grocery item. Disconnect and reconnect one client and compare final item versions.
4. A registers an appliance and warranty. Its date and reminder appear in the authorized calendar.
5. A uploads a synthetic private document. B cannot list, search, count or sign it. Grant B access, open it, revoke, and verify a fresh signing request fails.
6. Repeat the denial checks for a synthetic medical record, including for a family administrator. Inspect both dashboards and inboxes. Remove B and confirm shared subscriptions stop.

Use Jest for rules and scheduling, Supertest with seeded identities and the hosted development PostgreSQL and Storage for API and RLS tests, Playwright for keyboard navigation, responsive forms and multi-session flows, and Flutter tests for secure session restoration and API errors. CI runs deterministic delivery tests with a test transport; device acceptance separately exercises real FCM. Preserve synthetic fixtures, test results and failing request IDs with each release.

## Decisions to settle at review

Build a thin Flutter journey in Phase 2–3 so cross-client authorization and sync surface early. Reuse the upload pipeline for asset invoices before vault expansion. Calendar projections, one identity and one inbox remove duplicate lifecycle logic. Treat free deployment as a demonstration environment with best-effort timing. The pilot's first success measure is the completed acceptance exercise.
