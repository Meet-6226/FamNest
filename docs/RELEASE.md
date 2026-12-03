# Pilot release checklist

Use the hosted development project and synthetic accounts, scans and health records.

| Check | Evidence |
|---|---|
| API request validation | `npm run typecheck` and `npm test` |
| Browser navigation and narrow sign-in layout | Build web, then `npm run test:e2e -w @famnest/web` |
| Database access and job rules | Run each SQL file in `supabase/tests` with `supabase db query --linked -f <file>`. Each rolls back its test data. |
| Android API and rendering | Run Flutter analysis and widget tests. Build and install the test APK. Run the two-account scenario below with a physical device or Google Play emulator. |
| Storage and push configuration | Provide server-only Supabase key, worker secret and Firebase credentials. Set Android Firebase options. Check Cron and the authorized worker. |
| Hosted recovery | Complete the isolated database and object restore rehearsal in [the deployment guide](DEPLOYMENT.md). Record restore duration and compare restored access with original access rules. |

## Two-account rehearsal

1. Sign in as A on web and as B on Android. Create a family as A and join with B's verified email invitation code.
2. Assign B a task and check the reminder inbox after Cron runs. Complete it from B's device and record whether A receives the update on web.
3. Add and purchase items from different clients. Switch the device offline and online and confirm the list converges after reconnect.
4. Log an appliance, warranty and service. Add an invoice and verify the date in the calendar.
5. Upload a synthetic private document as A. Check that B cannot list or download it. Grant access, download it as B, revoke the grant and verify that a fresh download request fails.
6. Repeat the access checks using a synthetic health record. Remove B and verify that the family stream and future notifications stop after the next authorization check.
7. Verify Android camera and file selection, an opted-in push arriving in the background, and the notification opening the right account's inbox. Sign out and verify device deregistration.
8. Check that the export includes personal items and excludes the other account's private data. Rehearse account deletion using a disposable account with no owned families.

## Current gate

The release SQL suites, API tests, web production build, Playwright checks, and Flutter analysis and widget tests pass on the development checkout. The Android debug APK built successfully and its v2 signature verified. It targets the emulator API at `http://10.0.2.2:4000`. The Android device rehearsal, real private file transfer, FCM delivery, public demo deployment, and isolated restore rehearsal are open. Run the device rehearsal on a configured Android emulator or phone after enabling private storage and the dispatch worker. The JSON and CSV exports are available now. The roadmap's OCR, rotation, localization, and offline editing are post-pilot work.
