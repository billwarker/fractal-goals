# Media and storage connections

Attachments, Google Drive and Dropbox connections, uploads and previews.

Media has one structured attachment boundary: `models/storage.py`, `services/media_service.py`,
`services/storage_connection_service.py`, `services/storage_upload_service.py` and
`blueprints/storage_api.py`. User-owned Google Drive (`drive.file` + Picker) and Dropbox App Folder
connections retain encrypted credentials; originals stay in the provider. Pictures, video and audio
share one canonical type table (`storage_common.MEDIA_TYPES`, mirrored in `utils/cloudUpload.js`,
checked against `tests/fixtures/media_types.json`); aliases such as `audio/x-m4a` are canonicalized at
upload, provider-metadata and playback boundaries. `MediaAttachment` renders `<img>`, `<video>` (provider
poster) or `<audio>` (no poster) by kind. Notes link to scoped
media assets through `note_attachments`; goal notes/reviews/completion notes, sessions and activities reuse that
store. Goal descriptions link through `goal_attachments`, read on demand (`GET …/goals/<id>/attachments`,
`hooks/useGoalDescriptionAttachments.js`) so goal trees never load them, and saved with the goal update
(`attachments`). Media is playable, to its owner only, while attached to a live note or a live goal, or while not attached to anything yet (previews before saving). Text fields outside quick
bars use `notes/AttachableField` (paperclip menu, paste, drop, compact chips). OAuth combines single-use PKCE state with a dedicated browser-bound Lax callback cookie;
the main production auth cookie stays Strict. Shared note cards render `NoteMedia` / `MediaAttachment`. `hooks/useAttachmentDraft.js` owns a
note's draft attachments: device files, pasted and dropped pictures upload through `utils/cloudUpload.js`
with resumable chunks into the user's upload destination (`storage_connections.upload_default`, chosen in
Settings when several accounts are connected; otherwise the first connected one), and only finished uploads
reach the note payload. `NoteAttachmentsEditor` renders a draft for full composers; quick bars (goal
`SidePaneNotePanel`, session/activity/circuit `NoteQuickAdd`) use one paperclip, `notes/AttachMenuButton`,
offering this device or cloud storage. Session-side notes pass serialized attachments so outbox placeholders
render them; `useSessionNotes` sends only ids and descriptions. `CloudMediaDialog` only chooses existing files. A note's
"···" menu (`notes/NoteOptionsMenu`, body-portaled so cards keep their `content-visibility` containment;
toggling it mid-click crashed Chrome) opens attachment management, where `AttachmentFileRow` renames the
original in storage (extension fixed), removes it from the note, or moves it to the provider's trash and
drops it from every note (`MediaService.rename`/`delete_from_storage`). Connections carry an explicit
`status` (`active | reconnect_required | disconnected`); a revoked refresh grant becomes
`reconnect_required`. Settings → Cloud Storage (`components/settings/StorageConnectionsPanel.jsx`)
owns connect, reconnect and disconnect through `hooks/useStorageConnections.js`; provider OAuth returns
to `/storage/connected`, which reports an allowlisted result to open tabs and closes; a native app's returns to the
app, which finishes it signed in (`/storage/<provider>/complete`). Only `invalid_grant` ends a connection, and the
retention job keeps quiet ones alive. Session-note attachment
writes use the existing outbox; media bytes are online-only. Public landing publication strips
private attachment data, and exports omit credentials. Integrations remain unavailable without
provider configuration. Setup and real-account release gates:
[BYO media runbook](../architecture/BYO_MEDIA_RUNBOOK.md). Original audit and delivery evidence:
[BYO storage audit](../../planning/byo-storage-audit-2026-10-26.md).

Pasted Drive previews, direct HTTPS videos and Markdown image URLs remain supported by the
shared Markdown renderer; Drive resource keys survive preview normalization. `ComposeLinkPanel`
is the canonical link picker for inline and hoisted note composition.
