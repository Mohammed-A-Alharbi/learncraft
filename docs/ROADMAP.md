# Roadmap

## Now: local-first (done)

- Vaults in a folder you choose, on every platform; several vaults; watching the folder for outside changes.
- One file per item, so any folder sync tool (OneDrive, Dropbox, iCloud Drive, Syncthing, git) already keeps vaults in step across computers.
- Importing LearnCraft packages and backups.

## Phase 2: optional sync and accounts

Sync is optional and off by default. A vault stays a folder; sync copies changes between that folder and a server.

### Goals

- **Opt-in, per vault.** *Settings → Sync* turns it on for one vault; nothing leaves the device before that.
- **Bring your own backend.** A small `SyncBackend` interface, so a vault can be linked to a server the user runs. The first implementation targets a Postgres-based backend (for example a self-hosted Supabase project); others (WebDAV, S3-compatible storage, CouchDB) can follow.
- **Small, frequent changes.** Records are already one file each and carry a version; only changed records are sent. Page content is the large part: it is synced per page, and a later step sends block-level changes so typing one letter does not resend a page.
- **Works offline.** Changes queue locally and go out when the network returns.
- **Conflicts are kept, not lost.** When two devices change the same record, the newer write wins, and the other version is kept beside it for the user to look at.
- **Sign in with Google** (and email links) when the backend needs an account. Sign-in is needed only for sync.

### Design sketch

```text
VaultFs (folder)  ⇄  WorkspaceController  ⇄  SyncEngine  ⇄  SyncBackend
                          (records)          (queue,        (Supabase,
                                              versions,      WebDAV, …)
                                              conflicts)
```

- `SyncRecord` (`lib/data/sync_record.dart`) already has `version`, `deleted`, `dirty` and `conflict` fields, and deletes leave a tombstone payload. The engine fills these in; the vault format does not change.
- `.learncraft/sync/` keeps the queue and the last-seen version per record.
- Files (`files/<sha256>`) are content-addressed: upload once, never conflict.
- Realtime: the backend pushes changed record ids; the engine pulls them.

### Steps

1. `SyncBackend` interface and an in-memory backend for tests.
2. Sync engine with queue, versions and conflict copies, tested against the in-memory backend.
3. First real backend and account sign-in (Google), behind *Settings → Sync*.
4. Block-level page changes.
5. Shared vaults (read-only links, then shared editing).

## Later

- Flashcards and spaced repetition back on (`LcFeatures.cards`), with review on phones.
- Study schedule and reminders (`LcFeatures.schedule`).
- More languages for the interface.
- macOS shortcuts with ⌘ instead of Control.
- Plugin gallery to share JSON plugins.

Ideas and votes: open a [feature request](../../../issues/new?template=feature_request.yml).
