# FamNest

FamNest is a shared family workspace with personal accounts, a responsive Next.js frontend, a native Flutter Android app, one Express API and Supabase Auth and PostgreSQL.

The foundation implements registration, email verification, sign-in, password recovery, sign-out and profile read/update. The web app passes its Supabase access token to the API from the server. Android keeps its session in secure storage and calls the same API. SQL provisions each profile from its Auth identity and enforces owner-only access. Family workspaces, one-time invitations and member administration are available on web. Android supports workspace listing, creation, viewing members and joining by code. The web workspace now includes tasks, shopping lists, and a calendar agenda. Android supports personal and family tasks, shared shopping, calendar entries, household assets, private records and appointments, file and camera uploads, and the reminder inbox. See the [release checklist](docs/RELEASE.md) for the two-device rehearsal and configuration-dependent checks.

## Start locally

Use Node.js 22.15 or later, npm, the Supabase CLI, Flutter matching [the pinned Dart SDK range](apps/mobile/pubspec.yaml), and an Android emulator. Run the web app and Express API on your machine and connect both clients to a hosted Supabase Free development project.

1. Run `npm ci`. In a dedicated development project, copy the Project URL and publishable key from the Supabase Connect panel.
2. Apply the checked-in SQL migrations to the development project with `supabase login`, `supabase link` and `supabase db push --linked` on CLI 2.x (or `supabase db push --remote` on newer CLIs). Check the selected project and pending migrations before confirming. [Supabase migration guide](https://supabase.com/docs/guides/deployment/database-migrations)
3. In Supabase Auth URL Configuration, set the development Site URL to `http://127.0.0.1:3000` and allow these exact redirects:
   - `http://127.0.0.1:3000/auth/callback`
   - `http://127.0.0.1:3000/auth/callback?mode=reset`
   - `app.famnest://auth/callback`
   
   In the Auth email settings, enable email signup and confirmation and set the minimum password length to eight. Use an authorized project-team mailbox to exercise verification and recovery with the built-in sender. It has a low hourly limit. Open the email link on the browser or emulator that initiated the request. [Supabase email delivery](https://supabase.com/docs/guides/auth/auth-smtp)
4. Copy the API and web `.env.example` files to `apps/api/.env` and `apps/web/.env.local`. Set the same hosted `SUPABASE_URL` and publishable key in both. Run `npm run dev:api` and `npm run dev:web` in separate terminals. Visit http://127.0.0.1:3000.
5. From `apps/mobile`, run `flutter pub get`, then start the emulator with:

   ```sh
   flutter run \
     --dart-define=SUPABASE_URL=https://YOUR_PROJECT_REF.supabase.co \
     --dart-define=API_URL=http://10.0.2.2:4000 \
     --dart-define=SUPABASE_PUBLISHABLE_KEY=YOUR_PUBLISHABLE_KEY
   ```

   Replace the placeholders with the development project's values. The emulator uses `10.0.2.2` to reach Express on your computer.

Google sign-in requires configuring the Google provider in Supabase and the provider's OAuth console. Enable the web action with `GOOGLE_SIGN_IN=true` and the Android action with `--dart-define=GOOGLE_SIGN_IN=true` only after configuration. Register exact callback URLs for the chosen environment. For hosted deployments use HTTPS service endpoints and an HTTPS application origin.

## Verify

Run `npm run typecheck`, `npm test`, and `npm run build -w @famnest/web`. From `apps/mobile`, run `flutter analyze` and `flutter test`. With the hosted development project configured, create and verify two synthetic accounts, edit one profile on web, reopen it on Android, check account isolation, then exercise recovery and logout on both devices. The Supertest tests exercise routing with a test identity adapter. The development project is required to verify real tokens, RLS and email flows.

The [architecture](docs/ARCHITECTURE.md), [API proposal](docs/API.md) and [deployment plan](docs/DEPLOYMENT.md) cover future phases. The API exposes profile, family invitation, and coordination routes, plus `GET /health`. Web settings support personal JSON and task CSV exports, and account deletion with a recent session and server storage configuration. Application queries currently use PostgreSQL RPCs and Supabase RLS.

### Hosted API smoke test

With Express running against the hosted development project, create two verified synthetic accounts. Put the following values in a private, ignored file named `.env.hosted-test` at the repository root.

```dotenv
SUPABASE_URL=https://YOUR_PROJECT_REF.supabase.co
SUPABASE_PUBLISHABLE_KEY=YOUR_PUBLISHABLE_KEY
TEST_EMAIL_A=
TEST_PASSWORD_A=
TEST_EMAIL_B=
TEST_PASSWORD_B=
```

Run `node --env-file=.env.hosted-test apps/api/test/hosted-profile.mjs`. The check signs in both users, confirms each receives their own profile, rejects an invalid bearer token, and checks that the hosted Data API hides the other profile. Use the development project and test identities for this check. The family database regression checks run via `supabase db query --linked -f supabase/tests/families.sql` and roll back their synthetic data.

Run `supabase db query --linked -f supabase/tests/coordination.sql` to verify hosted coordination permissions, recurrence, and shopping changes. The test transaction rolls back all synthetic data.

## Assets, private files, and reminders

Open **Household Assets** in a family workspace to register assets, record warranty and maintenance dates, and log service. **Document Vault** and **Health Records** are personal by default. Select a family in the sidebar to grant a specific member read access. Appointments stay personal. The calendar includes warranty, maintenance, renewal, and appointment dates.

Metadata and the in-app inbox work with the existing publishable key. To enable private invoice and vault files, add `SUPABASE_SECRET_KEY` to the ignored `apps/api/.env` and restart Express. Copy the secret key from the development project's API Keys page. Keep it on the API server. For file validation and account isolation, use synthetic PDFs and images. Uploads accept one PDF, JPEG, or PNG per record or asset, up to 5 MB. The quota is 25 MB per person's vault or family's invoices.

Supabase Cron creates in-app notices every five minutes. Configure the optional dispatch worker for physical file cleanup and Firebase Android delivery using the [deployment guide](docs/DEPLOYMENT.md). Test the hosted rules with `supabase db query --linked -f supabase/tests/records_and_reminders.sql`. This rolls back its synthetic data.
