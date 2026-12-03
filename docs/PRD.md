# FamNest product requirements · Phase 0 proposal

FamNest gives adults one place to coordinate a household and keep personal records. A person can start alone, later join several households, and choose exactly which records each household sees. The first pilot uses synthetic files. Release evidence comes from two real client sessions backed by the same database.

## Who uses it and why

| Person | Journey | Successful outcome |
|---|---|---|
| An adult organizing their own papers | Register, verify email, choose Personal, upload a synthetic policy, enter its renewal date | The policy appears in their calendar. Creating a family later leaves it private. |
| A household organizer | Create a family on web, issue an invitation, assign a chore, add an appliance and enter its actual warranty end date | The dashboard shows the assignee's completion and the calendar links back to the warranty. |
| An invited relative | Open the invitation on Android, authenticate, review the family name, accept, complete the chore, mark milk purchased | Both devices converge after reconnecting. A second acceptance creates no extra membership. |
| An adult sharing a health record | Select a record, choose a current member, confirm read access, then revoke it | The recipient loses search, calendar, preview and new download access. Existing downloaded copies are outside FamNest's control. |

## First release

Deliver email/password and Google sign-in, verification and recovery, profiles, personal and multiple family contexts, expiring invitations and owner/admin/member roles. Include tasks with daily, weekly and monthly recurrence, shopping lists, assets with explicit warranties and maintenance dates, private documents, health records and appointments, calendar, in-app reminders and Android push. Web and Flutter for Android must support the same core journeys. Include account export, deletion and ownership transfer before real-household use.

Show actual authorized counts for due and overdue work, upcoming dates, shopping and assets. Each count opens its corresponding filtered list. Present an empty dashboard with relevant quick actions when a workspace is new.

## Navigation and interaction

| Surface | Destinations |
|---|---|
| Public web | Home, Features, About, Privacy, Terms, registration, verification, sign-in and password recovery |
| Web workspace sidebar | Dashboard and workspace switcher, Family (members and invitations), Tasks (personal and shared), Shopping, Assets (warranty and service history), Vault (mine and shared), Health (records and appointments), Calendar |
| Web utilities | Search, reminders, notifications, profile, preferences, export and deletion. Start reports with dashboard summaries. |
| Flutter | Splash and onboarding, sign-in and recovery, choose/create/join workspace. Home, Tasks, Family, Calendar and More tabs. More includes Shopping, Assets, Vault, Health, Notifications and Settings. Quick-add includes camera or file selection. |

Use warm neutral surfaces, deep teal actions, readable sans-serif body text at 16 px or larger on web, equivalent scalable mobile text, light/dark tokens and labeled icons. Pair status colors with words. Aim for 44 px touch targets, visible keyboard focus and 4.5:1 body-text contrast. Every data screen needs loading, empty, retry and access-lost states. Keep form values on recoverable failures. Show the selected audience before sharing.

## Scope decisions for review

Start with manual invitation delivery and one-time links/codes. This keeps invitations usable under hosted email restrictions. Limit each vault record to sharing within one selected family in the pilot. Make health sharing named-recipient only. Defer emergency profiles, medication schedules, comments, custom recurrence, chore rotation, OCR, exports of analytical reports, advanced analytics, biometric lock, offline editing and translation. Camera capture and personal data export remain in scope.

Use the two-client release exercise in [the roadmap](ROADMAP.md) as the pilot acceptance gate.
