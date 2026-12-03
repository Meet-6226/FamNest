# Authorization and data handling

| Operation | Owner of family | Administrator | Member |
|---|---|---|---|
| Read shared tasks, shopping and assets | Yes | Yes | Yes |
| Create household tasks, update shopping | Yes | Yes | Yes |
| Edit shared assets, manage others' chores, invite | Yes | Yes | No |
| Change roles, remove another member, transfer or delete family | Yes | No | No |
| Complete household task | Yes | Yes | Assigned member |
| Read private file or health record | Resource owner or explicit audience | Same | Same |
| Edit, share or delete a vault record | Resource owner | Same | Same |

Personal tasks and appointments start owner-only. A named grant gives read access only while both parties belong to its selected family. Family-wide document sharing requires an explicit action. Appointment access requires its own audience decision; the pilot keeps it personal even when a related health record is shared.

## Enforce the decision on every path

Verify signature using the project's trusted keys, approved algorithm, issuer, audience and expiry. Derive user ID from subject. Reject inactive profiles. Check parent-child relationships, workspace, role, ownership and grant inside each operation. Use default-deny RLS on exposed tables and restrict SQL function execution. Keep the service credential in the storage/identity administration adapter. Exercise both REST and direct Supabase access in integration tests.

Require HTTPS and allowlisted origins and redirect URLs. Use PKCE for mobile and browser sign-in. Prefer secure HttpOnly session cookies via a same-origin web session handler, with origin/CSRF checks on mutations. The web handler forwards the access token to Express. For browser Realtime use a short-lived access token in memory. Store Flutter refresh credentials in secure storage. On logout detach device, clear credentials, subscriptions and private caches. Reauthorize deep links and notification opens.

## Files and sharing

Limit to PDF, JPEG and PNG initially. Enforce byte limit while streaming, inspect signatures, parse expected format, cap decoded image dimensions and reject active or malformed content. Use random paths, private buckets, restricted signing credentials and sandboxed previews. Reserve quota under row lock before upload. Finalize only after validation and successful storage write. Expire reservations and retry orphan deletion. Proposed defaults are 5 MB per file, 25 MB per family for shared assets and 25 MB per individual for private uploads. Sharing a private file keeps the original billing owner and avoids exposing its size through family statistics.

Issue signed URLs with a proposed 60-second lifetime. Revocation blocks new links immediately on transaction commit. A prior link remains usable until expiry. Exclude URLs, filenames, tokens, health details and invite codes from logs, push payloads and analytics. Push a generic message and fetch the authorized item on open.

## Membership, invitations and deletion

Generate high-entropy one-time secrets with a cryptographic random generator. Store a keyed digest, bind to a verified email, expire after a proposed 48 hours, rate-limit redemption by account and source, and consume under lock. Allow manual sharing. Membership removal revokes grants, clears assignments, rotates subscription access and cancels future deliveries. Recheck recipient permission for existing inbox entries and queued sends.

Require recent authentication for export, transfer and account deletion. Block deletion while any family still requires ownership transfer or explicit dissolution. Mark account closing to stop access; persist a retryable cleanup job, remove private objects, grants and device registrations, then delete identity. Preserve surviving shared resources with nullable authors. Export only the requester's authorized personal data through a short-lived private download. Record administrative actions with minimal metadata. Define retention periods and exercise deletion from restored backups before a real-data pilot. Use synthetic records through initial testing. A separate security/privacy review gates real-household use.

## Implemented private file guarantees

Vault records start owner-only. Named family grants provide read access while both people remain members. Removing either member clears the grant. Appointments are personal, and in-app reminder reads and push claims revalidate their current sources. The push body contains a generic notice and an opaque inbox ID.

The API receives up to five million bytes, parses PDFs and re-encodes bounded JPEG and PNG images before storing them. PDFs are served as attachments. The private bucket has no authenticated-user write policy. The API signs a 60-second URL only after a database access check. Upload reservations serialize quota changes. The cleanup worker removes objects whose parent record was deleted and files stranded by expired reservations.

## Release controls

Workspace Realtime publishes an opaque family ID and change time. PostgreSQL grants reads only to current members. The web session keeps its access token on the server and streams invalidation events without carrying record content. Both clients refresh through the authorized API. Personal and vault changes produce no workspace signal.

Account export contains the caller's personal metadata. Deletion requires a recent verified sign-in and explicit confirmation. A database trigger prevents deleting owners before their workspaces have been transferred or removed. Deletion revokes memberships, deletes personal tasks, events and vault records, and lets shared household history remain with its workspace.
