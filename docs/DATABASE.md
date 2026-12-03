# Relational design · proposed logical SQL schema

Introduce each group with its feature migration. UUID primary keys default to generated values unless stated otherwise. Columns ending in _id reference the named entity. Use timestamptz for instants, date for printed dates, integer bytes for quotas and numeric for money with a currency code. Mutable rows carry created_at, updated_at and a version for concurrent edits.

| Table | Core columns and relational constraints |
|---|---|
| profiles | id PK/FK → auth.users.id ON DELETE CASCADE, display_name, timezone, language, account_state |
| families | id, name, owner_id → profiles. A deferred composite FK (id, owner_id) references family_members(family_id,user_id). |
| family_members | family_id, user_id, joined_at, is_admin. Unique (family_id,user_id). Derive owner role from families.owner_id. |
| family_invitations | family_id, issuer_id, intended_verified_email, secret_digest unique, expires_at, consumed_at, cancelled_at. Lock on acceptance. |
| tasks | owner_id, optional family_id, title, description, priority, status, due_at, optional series_id, occurrence_key. Unique (series_id,occurrence_key). |
| task_assignments / task_completion_history | task_id, user_id unique per assignment. History holds task_id, actor_id, completed_at and previous status. Complete and append history atomically. |
| recurring_task_rules | creator_id, optional family_id, frequency, local_start, timezone, next_occurrence. Use the final valid day for short months. Generate each occurrence once. |
| shopping_lists / shopping_items | List has family_id, name, archived_at. Item has list_id, label, quantity, unit, category, added_by, purchased_by, purchased_at. |
| assets / asset_warranties | Asset has family_id, name, category, purchased_on, optional price and return_by. Warranty has asset_id, provider, starts_on, ends_on and terms. Check end ≥ start. |
| service_records / maintenance_schedules | asset_id, service date, notes and optional cost, or next_due_on and interval. |
| documents / health_records | Each has owner_id, title, category, optional sharing_family_id. Document adds issued_on, expires_on, description and audience (private, selected, family). Health adds consultation_on, clinician, facility and notes. |
| document_permissions / health_record_permissions | Resource FK, family_id, recipient_id. Unique resource/recipient pair. Composite FKs bind grant to resource sharing family and current membership. |
| file_objects | uploader_id, optional billed_family_id, unique random object_key, detected_type, bytes, state, reservation_expiry. |
| document_files / health_record_attachments / asset_attachments | Parent FK and file_id unique. Bind upload to exactly one parent on finalization. Attachment access inherits that parent. |
| storage_usage | Personal owner or family FK (exactly one), reserved_bytes, committed_bytes. Unique per quota owner. |
| health_appointments / calendar_events | owner_id, optional record_id for appointment, starts_at, ends_at, timezone, title. Manual events may have family_id or an all-day date range. Appointments default private. |
| reminders | recipient_id, typed source FK, occurrence_key, offset_minutes, due_at. Exactly one source FK among task, warranty, maintenance, document, appointment, invitation or event. |
| reminder_deliveries | reminder_id, channel, target_key, state, attempts, next_attempt_at, lease_until. Unique (reminder_id,channel,target_key). |
| notifications / device_tokens | Inbox holds recipient_id, reminder_id unique per recipient, read_at. Device has user_id, unique token, installation_id, refreshed_at and disabled_at. |
| notification_preferences / audit_logs | Preferences unique by user, module and channel. Audit stores actor, action, opaque resource ID, timestamp and outcome. |

## Transaction and lifecycle rules

Create family and owner membership together. Lock family rows for owner transfer, leave and removal. Ensure assignment and grant targets belong to the same family inside each write transaction. Remove assignments and grants on departure. Preserve personal records and remove family audience when their owner leaves. Family-owned tasks, shopping and assets survive departure of their creator. Nullable historical actor references use SET NULL. Require ownership transfer or confirmed family deletion before deleting an owner account.

Cascade child rows on parent deletion, including reminders and grants. Queue durable object deletion before removing file metadata. Reconcile expired reservations, unreferenced objects and failed deletes. The worker locks eligible deliveries using FOR UPDATE SKIP LOCKED, leases them, rechecks source access and preferences, then delivers. Apply capped exponential backoff and terminal failure. A crash after FCM accepts a message can repeat a push. Include a stable delivery ID for client deduplication. The inbox has one durable occurrence.

Index membership by user/family, grants by recipient/resource, tasks by family/due_at and reminders by due_at. Add a partial delivery index on next_attempt_at for pending/retry states. Index searchable titles as modules land. Apply authorization before search ranking, counts and pagination.

## Implemented family schema

The Phase 2 migration stores the owner as a membership role and enforces at most one owner with a partial unique index. A transaction creates the workspace with its owner, and the ownership-transfer transaction replaces that owner in two ordered updates. Direct table access is denied. The authenticated database command checks the current identity, role and invitation inside the transaction. This also enforces the same rules for requests made directly through the Supabase Data API.

## Implemented coordination schema

The current migration adds tasks, shopping lists and items, and timed calendar events. Family mutations serialize with membership changes on the workspace row. Task completion locks the occurrence and persists its completion and successor together. The unique predecessor protects against duplicate recurrence. A departure trigger clears open task assignments. UTC recurrence and an agenda view are the initial implementation. Family web pages refresh while visible and on focus.
