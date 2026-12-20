# Hosted sync design note (v0.55+)

Status: **design only** — nothing here ships in v0.50. The full spec is
`2026-12-17-hosted-sync-spec.md` (v0.60); this note stays as the decision record.

## Why this note exists

NowPill is local-first: Drift/SQLite on the device, JSON backup, and optional
folder sync through a user-chosen folder (Syncthing, Dropbox, iCloud Drive…).
The v0.50 planning session said a hosted sync service is *open* as a future
direction. This note records what such a service would have to be so the
decision can be made deliberately later, not by accident.

## Goals

- Make multi-device use work without the user owning a sync transport.
- Keep the app fully usable offline and without an account.
- Keep the privacy posture: no tracking, no ads, data readable only by the
  user (and the server operator only if they can read storage).
- Reuse the existing merge engine and envelope format rather than inventing a
  second sync model.

## Non-goals

- Real-time collaboration, shared households, or public profiles.
- Server-side analytics, habit processing, or ML.
- Replacing the local database with a remote one. The device stays the source
  of truth for its own writes.

## Account model

- **Optional account.** A user can create one from Settings → Sync to use
  hosted sync; folder sync stays available with no account.
- Identity is an email or a username plus a password, or a device-pairing
  code so a second device joins without typing credentials.
- One account owns multiple **spaces** (default: one). Each space has many
  devices.
- The account is deliberately thin: no profile, no avatar, no social graph.
- Deleting the account deletes the server-side envelopes; the device copy is
  untouched.

## Server shape

- A small stateless HTTP service plus object/blob storage:
  - `POST /auth/*` — register, login, refresh, device pairing.
  - `GET/PUT /spaces/{id}/devices/{deviceId}/envelope` — each device uploads
    its own envelope, like the folder-sync file per device.
  - `GET /spaces/{id}/changes?since=…` — list other devices' envelope
    versions (etag + updatedAt) so clients download only what changed.
  - `POST /spaces/{id}/keys` — wrapped space keys for new devices.
- Self-hostable first: a single container plus Postgres/SQLite and a volume.
  The official instance is a convenience, not the only option.
- No envelope parsing on the server: it stores opaque bytes per device. The
  server never needs the habit data to sync it.

## Transport and merge

- The existing per-device envelope (schema-versioned JSON, tombstones
  included) is uploaded whole. Downloads fetch other devices' envelopes and
  run `mergeEnvelopes` exactly as folder sync does today.
- LWW + tombstones + deterministic tie-break stay the merge rule. Moving to
  logical clocks (see the v0.50 audit) would be a shared improvement for both
  folder and hosted sync, not something hosted sync invents.
- Sync triggers: app launch, resume, after a write (debounced), and manual.
  Same coordinator shape as folder sync.

## Conflict UX

- Merge is automatic and silent, as today.
- Settings shows per-device last upload/download, space size and a "sync now"
  action (the v0.50 backup health card is the visual precedent).
- A row that lost a merge is recoverable from the automatic daily backup;
  the note should point at that instead of building a conflict editor.

## Encryption

- **Envelope encryption:** each space has a symmetric key generated on the
  first device. Envelopes are encrypted client-side; the server stores opaque
  blobs. New devices receive the key wrapped with a pairing secret.
- **At rest:** the server operator's storage is encrypted; if the key lives
  only on devices, the operator cannot read habit data.
- **In transit:** TLS everywhere.
- **Account auth** is separate from the space key: a stolen password must not
  decrypt data without a device secret. Password login can fetch a wrapped
  key only after a second factor or a device-held secret.
- This is the one part that may need a new dependency (AEAD + KDF); the v0.50
  guardrail allows a dependency only when a feature is impossible without it.

## Migration and coexistence

- Folder sync and hosted sync are mutually exclusive per space to avoid two
  writers with different transports; switching is explicit and keeps local data.
- A user can export an envelope and import it into a hosted space (the existing
  replace-all path).
- Envelope schema upgrades ride the existing import versioning (v1–v15 today).

## Privacy and store implications

- Privacy policy must name the hosted operator, what is stored (encrypted
  envelopes, account identifiers, device ids), retention and deletion.
- Play data safety: "data collected: app activity? No" only if envelopes are
  truly unreadable to the operator; account identifiers are collected.
- No third-party SDKs in the sync client.

## Open questions

1. Who runs the official instance, and what does it cost? (Free tier? Paid?)
2. Is account creation in-app or web-only?
3. Which KDF/AEAD? Argon2id + XChaCha20-Poly1305 is the default lean.
4. Do we need logical clocks before hosted sync, or is LWW acceptable for v1?
5. How long are envelopes retained, and how are abandoned devices pruned?
6. Should the server support envelope history (restore a space to a date), or
   is the per-device latest envelope enough?

## Phased plan

1. **Spec + threat model** (this note expanded): account, keys, API, privacy.
2. **Shared transport abstraction**: extract the folder sync coordinator's
   envelope exchange so a second backend can plug in without touching merge.
3. **Server MVP** (self-hostable): auth, envelope upload/download, device list.
4. **Client MVP**: account UI, encrypted envelopes, sync status card.
5. **Migration + store docs**, then an opt-in beta.

Each phase is independently shippable; none of it touches the local-first
default.
