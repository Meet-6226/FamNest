# REST contract · pilot proposal

All paths are relative to /api/v1. Clients authenticate directly with Supabase for registration, verification, password recovery, Google OAuth, refresh and logout. Protected requests send Authorization: Bearer <access_token>. The server derives the actor from that token. A familyId selects a context and always requires membership verification.

| Resource | Operations | Input and result |
|---|---|---|
| Profile | GET, PATCH, DELETE /profile · POST /profile/export | PATCH accepts displayName, timezone, language. Export requires recent authentication. Deletion returns 202 with job ID after ownership checks. |
| Families | GET, POST /families · GET, PATCH, DELETE /families/{id} | Create with name. Return family ID and caller role. Confirm deletion explicitly. |
| Membership | GET /families/{id}/members · PATCH, DELETE /families/{id}/members/{userId} · POST /families/{id}/transfer | PATCH accepts admin/member. Transfer accepts a current member ID. DELETE self leaves the family. |
| Invitations | GET, POST /families/{id}/invitations · DELETE /families/{id}/invitations/{inviteId} · POST /invitations/accept or /invitations/reject | Create with intendedEmail. Return secret once. Accept with token and matching verified account, return membership. |
| Tasks | GET, POST /tasks · GET, PATCH, DELETE /tasks/{id} · POST /tasks/{id}/assign or /tasks/{id}/complete | Create with title, optional familyId, dueAt, priority and recurrence. Assign with userId. Completing an already completed occurrence returns its current state. |
| Shopping | GET, POST /shopping-lists · GET, PATCH /shopping-lists/{id} · POST /shopping-lists/{id}/items · PATCH, DELETE /shopping-lists/{id}/items/{itemId} | Create list with familyId/name. Item writes accept label, quantity, unit or purchased. Server records actor and time. |
| Assets | GET, POST /assets · GET, PATCH, DELETE /assets/{id} · GET, POST /assets/{id}/{warranties,service-records,maintenance-schedules} | Record actual purchase and coverage dates. Return distinct IDs for asset and related records. |
| Vault | GET, POST /documents and /health-records · GET, PATCH, DELETE each /{id} | Create private metadata with title/category. PATCH audience explicitly. Named health grants only. |
| Sharing | POST /{documents,health-records}/{id}/share · DELETE /{documents,health-records}/{id}/share/{userId} | Owner supplies familyId and recipientId. Return grant. Revoke returns 204. |
| Files | POST /{documents,health-records,assets}/{id}/files · POST /{documents,health-records,assets}/{id}/files/{fileId}/download-url | Multipart file, max 5 MB. Success returns file ID and detected type. Signing returns url and expiresAt after checking parent and attachment. |
| Calendar | GET /calendar · GET, POST /events and /appointments · GET, PATCH, DELETE each /{id} | Calendar requires from/to. Each entry includes sourceType, sourceId and either dates or timestamps. Write only to source endpoint. |
| Delivery | GET, POST /reminders · PATCH, DELETE /reminders/{id} · GET /notifications · PATCH /notifications/{id} · POST /notifications/read-all | Schedule using accessible source, occurrence and offset. Recipient comes from identity. Read actions affect only own inbox. |
| Devices | PUT, DELETE /devices/{installationId} · GET, PATCH /notification-preferences | Register token and platform. Rotate token on refresh. Remove installation association on logout. |
| Queries | GET /dashboard · GET /search | Workspace, date interval and permitted filters. Search accepts q, type and cursor. Both apply source authorization before aggregation. |

## Wire conventions

Collections return {"data":[],"nextCursor":null}. Use stable ordering with an ID tie-breaker, opaque cursors and a proposed maximum page size of 100. Singular success wraps the entity in data. Create returns 201, delete 204. Send version with mutable PATCH requests. A stale version returns 409 and the client reloads. Reject unknown input fields. Represent all-day dates as YYYY-MM-DD and instants as ISO 8601 with offset.

Example task creation and response:

```http
POST /api/v1/tasks
Content-Type: application/json
Authorization: Bearer <access_token>

{"title":"Book appliance service","familyId":"8d193a33-432f-4611-bc4d-ce4777f064f8","priority":"medium"}
```

```json
{"data":{"id":"9c193a33-432f-4611-bc4d-ce4777f064f8","title":"Book appliance service","familyId":"8d193a33-432f-4611-bc4d-ce4777f064f8","priority":"medium","status":"pending","version":1}}
```

Errors return {"error":{"code":"VERSION_CONFLICT","message":"This item changed. Reload and try again.","requestId":"…"}}. Use 400 for malformed input, 401 for expired identity, 403 for a forbidden action on a visible resource, 404 for invisible or missing records, 413 for oversized bodies, 415 for unsupported content, 409 for storage quota or version conflicts and 429 for throttling. Freeze endpoint-specific OpenAPI schemas with each implementation milestone.

## Implemented family routes

The family API is live on the development schema. Workspace selection uses `GET /families`, which returns each current membership with the workspace name and role. Ownership transfer uses `POST /families/{id}/transfer/{userId}`. Deletion requires a JSON body with `{"confirmation":"DELETE"}`. Family and invitation mutations other than creation use status 200 with an ID. Invitation creation returns the one-time code, while invitation listing returns pending recipient addresses and expiration times. Share the code manually or use the web invitation link after the recipient signs in.

## Implemented coordination routes

`GET /coordination?family=<uuid>` returns tasks, active shopping lists with items, and an ordered calendar agenda for that family. Omit the family to read personal tasks and events. The agenda covers the previous day through the upcoming 90 days and projects open task deadlines from the original tasks. The overview caps tasks and agenda entries at 100 each, shopping lists at 30, and items at 100 per list.

Use `POST /tasks`, `POST /tasks/{id}/complete`, `POST /tasks/{id}/assign`, and `DELETE /tasks/{id}`. A recurring task requires a due time. Completion retains prior occurrences, creates at most one successor, and keeps the original UTC day of the month where possible. Use `POST /shopping-lists`, `POST /shopping-lists/{id}/archive`, and `POST /shopping-lists/{id}/items`. PATCH an individual item with a boolean `purchased` value or DELETE it. Use `POST /events` and `DELETE /events/{id}` for timed manual events. Mutations accept selected scope in the JSON `family` field. Timestamps are ISO 8601 instants.

## Implemented assets, vault, and reminder routes

- Assets use `GET /assets?workspace=<uuid>`, `POST /assets`, `PATCH /assets/{id}`, `DELETE /assets/{id}` and `POST /assets/{id}/service`. Family members read. Owners and admins manage assets.
- Vault records use `GET /vault?kind=document|health|appointment&query=<title>` and `POST /vault`, `PATCH /vault/{id}`, or `DELETE /vault/{id}`. Grant and revoke named members via `POST` and `DELETE /vault/{id}/grants` with family and recipient IDs. Appointments remain owner-only.
- Upload a PDF, JPEG, or PNG with `POST /private-files/{asset|record}/{id}/upload` and a raw `application/octet-stream` body. Family admins attach asset invoices and vault owners attach their own files. `POST /private-files/{asset|record}/{id}/download` issues a 60-second attachment URL after authorization.
- `GET /reminders` returns the current user's inbox and push preference. `GET /reminders/agenda` projects private renewal and appointment dates. Pass `target=<family-id>` for authorized warranty and maintenance dates. Use `POST /reminders/{id}/read`, `POST /reminders/read-all`, and `PATCH /reminders/preferences`. POST and DELETE `/reminders/devices` register and remove Android tokens.

## Release account and collaboration routes

`GET /profile/export` returns the caller's personal metadata as an attachment. The web settings page also provides a UTF-8 CSV of personal tasks. `DELETE /profile/account` accepts `{"confirmation":"DELETE MY ACCOUNT"}`, requires a recently verified sign-in, and refuses to delete an account that owns a family. It requires the API's server-only Supabase key.

Workspace Realtime sends RLS-protected change signals. The web client subscribes through `GET /workspace/updates?family=<uuid>`, which reads the session on the server and forwards invalidations over server-sent events. Android listens to the same signal table using its existing session. Clients fetch content separately through Express.
