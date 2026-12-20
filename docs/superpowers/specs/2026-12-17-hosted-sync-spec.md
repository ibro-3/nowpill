# Hosted sync — full spec

Status: **spec only**, no code. Expands
`2026-12-15-hosted-sync-design.md` (the decision note) into something a server
and a client could be built from. NowPill stays local-first: the app is fully
usable offline and without an account, and hosted sync is opt-in.

## 1. Goals and non-goals

Goals:

- Multi-device sync without the user owning a transport (today: a folder).
- Reuse the existing envelope format and merge engine (`sync_merge.dart`:
  LWW + tombstones + content tiebreak).
- End-to-end confidentiality: the server stores opaque encrypted envelopes.
- Self-hostable: the official instance is a convenience, not the only option.

Non-goals:

- Real-time collaboration, shared households, public profiles.
- Server-side analytics, habit processing or ML.
- Replacing the local database: the device is the source of truth for its own
  writes.
- A web client or account management portal in this phase.

## 2. Account, space and device model

```
Account (email/username + password)
└── Space (default: one; envelope namespace)
    ├── Device A (id, name, platform, lastSeen, keyWrap)
    ├── Device B
    └── ...
```

- The account is deliberately thin: no profile, avatar or social graph.
- A space holds devices; each device uploads its own envelope, exactly like
  the per-device files in folder sync.
- Device identity is a client-generated UUID persisted locally (like the
  existing sync device id).
- Deleting the account deletes server-side envelopes and keys; the local
  database is untouched.

## 3. Key hierarchy

```
pairing secret (short code / QR)
   └── device key DK  (HKDF from pairing secret + device nonce)
         └── unwraps space key SK  (per space, generated on the first device)
               └── encrypts every envelope (AEAD)
```

- **Space key (SK):** random 32 bytes, created by the first device of a space.
- **Device key (DK):** derived on the joining device from the pairing secret
  (shown as a short code + QR by an existing device) mixed with the device
  nonce. Never sent to the server.
- **Wrapped SK:** stored per device on the server (`wrappedKey` blob), encrypted
  with DK. A new device fetches its wrap after pairing, unwraps locally.
- **Account password:** authenticates to the server, but never unwraps SK. A
  stolen password alone cannot decrypt data.
- **Recovery key:** a high-entropy key shown once at account creation,
  wrapped around SK and stored in the account so a user who loses every device
  can recover. Optional but recommended; the UI must state that losing both
  devices and the recovery key means data loss.
- **Rotation:** removing a device rotates SK (new SK wrapped for the remaining
  devices; the removed device's wrap is deleted). Old envelopes are re-encrypted
  lazily on next upload; the server deletes the removed device's envelope.

Crypto choice: Argon2id (KDF for password-derived material) +
XChaCha20-Poly1305 (AEAD). This is the only part that needs a new dependency;
justify it in the release that implements it.

## 4. API contract

Base: `https://sync.nowpill.example/v1`. JSON, TLS only. Auth:
`Authorization: Bearer <access token>` (short-lived) + refresh token.

| Method | Path | Body | Response |
| --- | --- | --- | --- |
| POST | `/auth/register` | `{username, password, recoveryKeyWrap?}` | `201 {accountId, accessToken, refreshToken}` |
| POST | `/auth/login` | `{username, password}` | `200 {accessToken, refreshToken}` |
| POST | `/auth/refresh` | `{refreshToken}` | `200 {accessToken}` |
| POST | `/auth/pair` | `{pairingSecretHash, deviceNonce, wrappedKey}` | `201 {deviceId, wrappedKey}` |
| POST | `/spaces` | `{name?}` | `201 {spaceId}` |
| GET | `/spaces` | — | `200 [{spaceId, name, deviceCount}]` |
| GET | `/spaces/{id}/devices` | — | `200 [{deviceId, name, platform, lastSeen, envelopeEtag, envelopeUpdatedAt}]` |
| PUT | `/spaces/{id}/devices/{deviceId}/envelope` | encrypted bytes + `If-Match: <etag>` | `200 {etag, updatedAt}` / `412` on conflict |
| GET | `/spaces/{id}/devices/{deviceId}/envelope` | — | `200 bytes, ETag` / `304` |
| GET | `/spaces/{id}/changes?since=<cursor>` | — | `200 {devices: [{deviceId, etag, updatedAt}], cursor}` |
| DELETE | `/spaces/{id}/devices/{deviceId}` | — | `204` (rotates SK client-side first) |
| PUT | `/spaces/{id}/devices/{deviceId}/key` | `{wrappedKey}` | `204` |
| DELETE | `/account` | `{password}` | `204` |

Rules:

- The server never parses envelopes; bytes are opaque.
- `PUT envelope` is conditional (`If-Match`); the client retries with the new
  etag after a `412` by merging first.
- Idempotency: `PUT` with the same bytes and etag returns `200` with the same
  etag.
- Rate limits: per-account and per-IP; `429` with `Retry-After`.
- Errors: `{error: {code, message}}`; codes are stable strings.
- No tracking headers; access logs keep only method, path, status, bytes and a
  hashed account id, retained 30 days.

## 5. Sync flow and triggers

1. On launch/resume/write (debounced)/manual: if a space is configured, run the
   coordinator.
2. Merge locally as folder sync does (merge own DB with downloaded envelopes).
3. Upload this device's merged envelope (`PUT`, conditional).
4. Download other devices' changed envelopes (`changes?since`).
5. Merge again if any arrived; write the new cursor locally.

Same debounce and coordinator shape as folder sync. Failures retry with
backoff and surface in Settings (last upload/download, error).

## 6. Conflict UX

- Merge is automatic and silent, as today.
- Settings → Sync shows per-device last upload/download, space size and a
  "Sync now" action (the backup health card is the visual precedent).
- A row that lost a merge is recoverable from the automatic daily backup; the
  UI points there instead of building a conflict editor.

## 7. Threat model (STRIDE per asset)

Assets: **E** envelopes (habit data), **K** space key, **C** credentials,
**M** metadata (device count, sizes, timestamps).

| Threat | Against | Mitigation |
| --- | --- | --- |
| Spoofing | account | password + rate limiting; device pairing requires an existing-device secret |
| Tampering | E | AEAD (XChaCha20-Poly1305) with SK; server cannot forge readable data |
| Repudiation | — | out of scope (single-user product) |
| Information disclosure | E | client-side encryption; server stores blobs only |
| Information disclosure | K | DK never leaves the device; SK wrapped per device; recovery key offline |
| Information disclosure | M | minimal metadata by design; documented in the privacy policy |
| Denial of service | service | rate limits; self-hosting escape hatch |
| Elevation of privilege | account | stolen password alone cannot unwrap SK; device revoke rotates SK |

Residual risks:

- A compromised device can read everything that device can unwrap; rotation on
  revoke limits the window, not the past.
- Metadata leaks (how many devices, when they sync, payload sizes). Padding to
  4 KB buckets reduces size leakage.
- The recovery key is a single point of failure if stored carelessly; the UI
  must be explicit.

## 8. Retention and deletion

- Envelopes: kept while the device exists; overwritten in place (latest only,
  no history in v1).
- Account deletion: everything for the account, immediately; backups expire in
  30 days.
- Abandoned devices: a device not seen for 180 days is flagged; deleting it is
  a user action (or opt-in auto-prune after another 180 days).
- Server logs: 30 days.

## 9. Self-host deployment

One container (server + SQLite) or server + Postgres, a volume for envelope
blobs, TLS in front. Env: `DATABASE_URL`, `STORAGE_DIR`, `JWT_SECRET`,
`MAX_ENVELOPE_BYTES`. No envelope content ever touches the database in
readable form.

## 10. Privacy and store implications

- Privacy policy names the operator, what is stored (encrypted envelopes,
  account identifiers, device ids, metadata), retention and deletion.
- Play data safety: account identifiers are collected; app activity is
  "encrypted, not readable by the developer" only if envelope encryption ships
  exactly as specified here.
- No third-party SDKs in the sync client.

## 11. Migration and coexistence

- Folder sync and hosted sync are mutually exclusive per space; switching is
  explicit and keeps local data.
- Import an envelope into a hosted space through the existing replace-all path.
- Envelope schema upgrades ride the existing import versioning (v1–v15 today).

## 12. Phased milestones

1. **Spec + threat model** (this document) and a crypto design review.
2. **Shared transport abstraction**: extract the folder coordinator's envelope
   exchange so a second backend plugs in without touching merge.
3. **Server MVP** (self-hostable): auth, envelope upload/download, device list.
4. **Client MVP**: account UI, pairing, encrypted envelopes, sync status card.
5. **Migration + store docs**, then an opt-in beta.

Each phase ships independently; none of it touches the local-first default.

## 13. Open questions

Resolved from the decision note:

- Account creation is in-app (settings → sync), not web-only.
- v1 keeps LWW; logical clocks are a separate improvement for both
  transports.
- The server keeps only the latest envelope per device; no history in v1.

Remaining:

1. Who runs the official instance, and what does it cost (free tier? paid)?
2. Pairing UX: short code, QR, or both?
3. Recovery key: mandatory at account creation or optional?
4. Auto-prune abandoned devices, or always a user action?
