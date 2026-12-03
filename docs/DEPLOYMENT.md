# Zero-budget deployment and recovery plan

Phase 0 defines the target topology. Run the clients and API on a developer machine against a dedicated hosted Supabase Free development project. Apply migrations and configure Auth using the [repository setup guide](../README.md). Use synthetic files and accounts. Pin compatible SDKs and lockfiles during foundation setup. Store migrations under supabase/migrations and synthetic fixtures in supabase/seed.sql.

## Hosted constraints to verify before provisioning

| Service | Constraint and pilot response |
|---|---|
| Supabase Free | Budget for 500 MB database per project and 1 GB object storage. Monitor egress, active users, Realtime messages/connections and function usage in the organization dashboard. Small files can still generate substantial egress through repeated previews. [Billing allowances](https://supabase.com/docs/guides/platform/billing-on-supabase) |
| Supabase Auth | Default mail delivery is limited to authorized team addresses and has a low hourly cap. Exercise full email flows with an authorized team mailbox in the development project. For an external demo use configured Google OAuth or an approved existing SMTP service. Manually distribute family invites. [Email delivery](https://supabase.com/docs/guides/auth/auth-smtp) · [Auth rate limits](https://supabase.com/docs/guides/auth/rate-limits) |
| Render Free | Idle services spin down after 15 minutes. Free instance hours are shared within the workspace. Use persistent PostgreSQL job state and an ephemeral API filesystem. Frequent Cron calls can keep the API awake and consume the shared allowance. [Render Free](https://render.com/docs/free) |
| Vercel Hobby | Personal, non-commercial usage with plan caps. Confirm demo eligibility and usage before publishing. Use the provided subdomain. [Hobby plan](https://vercel.com/docs/plans/hobby) |
| Firebase | FCM is available at no cost. Configure messaging only. Validate Android delivery on a physical test device. [Firebase pricing](https://firebase.google.com/pricing) |

Check actual dashboard allowances and inactivity/pause status before each hosted rehearsal. Review storage and egress after upload tests. Enforce per-user/family quotas below provider limits. Return retryable service errors during outages, suspend new uploads before exhausting capacity, and preserve existing reads where available. Billing upgrades require an explicit decision.

## Release sequence

1. GitHub Actions installs locked dependencies, type-checks, runs migration and RLS checks against a dedicated hosted test project on trusted workflows, runs Jest/Supertest, Playwright and Flutter tests, and builds each client. Keep secrets away from untrusted pull-request jobs.
2. Create a free Supabase demo project only at deployment time. Apply reviewed SQL migrations, create the private bucket, configure Auth redirects, OAuth, RLS and restricted DB roles. Back up before schema changes.
3. Deploy apps/api on Render with HTTPS, health endpoint and explicit origin allowlist. Configure server-only database, signing, invitation digest, Cron and FCM credentials through the host secret manager. Register the authenticated Cron endpoint and verify a due synthetic job survives an API restart.
4. Deploy apps/web on Vercel. Configure API origin, Supabase URL and publishable key. Keep refresh credentials within the session handler. Restrict OAuth callbacks to registered web and mobile URLs.
5. Build a signed Android test APK with the demo endpoints and public client configuration. Keep signing material outside source control. Run the two-client release exercise and inspect quota dashboards before sharing the demo.

## Restore and rollback rehearsal

Before release or a destructive migration, take an encrypted logical database backup and separately copy private bucket objects with a manifest of keys, byte lengths and checksums. Capture Auth configuration, identity records through a supported export, migration revision, scheduled jobs and secret references. Restrict access to backup custodians. Record backup timestamp and expected loss window.

Restore into an isolated recovery project within the available free-project allowance with Cron, outbound push and email disabled. Restore identity rows and schema in dependency order, load application rows and objects, compare manifest and row counts, reapply policies and validate access using two synthetic accounts. Reconcile deletion requests made after backup. Verify upload reservations, expired invites and outstanding deliveries before enabling jobs. Record actual recovery duration and missing records. For a bad client/API release redeploy the previous compatible build; use additive migrations and a tested forward repair for schema changes.
