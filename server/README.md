# Veloq private development service

This is an optional companion for the native Veloq logbook. It is **not a hosted service**. Run one instance for private development, use throwaway accounts, and keep the phone's local recorder usable without it. The service has no analytics, external API keys or dependency downloads.

## Run it

Use Python 3.11+ built with SQLite and OpenSSL's scrypt. From the repo root:

```sh
python3 server/veloq_server.py
# or on Windows:
./server/Start-VeloqServer.ps1
```

It prints its loopback address. The default is `http://127.0.0.1:8765`, with JSON API under `/v1`. Use `--port 8766` or `--db PATH` to override (`-Port` and `-Database` for the Windows launcher). The Windows launcher also recognizes a compatible Python bundled with Blender; it installs nothing. SQLite lives outside the project by default: `%LOCALAPPDATA%\VeloqDev\veloq.sqlite3` on Windows, `~/Library/Application Support/VeloqDev/veloq.sqlite3` on macOS, or `VeloqDev/veloq.sqlite3` under the user's XDG data directory on Linux. Keep the database local and out of backups if testing deletion. Ctrl+C stops the service.

On a Mac, the iOS Simulator can use the Mac's loopback service for debug builds that allow it. **An iPhone's 127.0.0.1 is the iPhone, not the Windows PC or Mac.** For a two-phone test use an HTTPS endpoint you control with a certificate both phones trust. Place an authenticated/network-restricted, TLS-terminating reverse proxy on the private test network; forward to loopback, set the upstream Host header to `127.0.0.1:8765`, and disable URL/body/access logging (the invite preview path contains its code). The native client should use the HTTPS origin. Do not expose this Python HTTP server on the public internet, tunnel it to an untrusted provider, add arbitrary cleartext ATS exceptions, or bypass certificate checks. The server intentionally has no LAN bind flag.

If a trusted **tailnet-only** HTTPS proxy preserves the client's Host instead of rewriting it to loopback, configure the exact hostname from your private proxy (the following is an example, not a real service):

```sh
python3 server/veloq_server.py --https-host byte.example.ts.net
# Windows:
./server/Start-VeloqServer.ps1 -HttpsHost byte.example.ts.net
```

The additional Host is limited to that DNS name and its default HTTPS `:443` form. URLs, wildcard hostnames, IP addresses and explicit ports are rejected. This flag neither binds publicly nor configures a certificate, tunnel, firewall, access rules, or a proxy. Restrict the proxy to authorized test devices, verify network access restrictions independently, forward only to this loopback service, and never use a public tunnel or Funnel mode. Veloq still requires its own bearer session: proxy headers, even `Tailscale-User-Login`, confer no account privileges. Disable proxy request/URL logging or avoid using that proxy for real data. The user must consent to any private-network or third-party account setup separately.

Run the integration suite using a temporary database and a real loopback HTTP listener:
```sh
python3 -m unittest discover -s server -v
# Windows PowerShell, including the actual executable smoke test:
./server/Start-VeloqServer.ps1 -Check
```

## Contract

All paths below are relative to `/v1`. JSON request and response objects use camelCase. Except for register and login, every endpoint needs `Authorization: Bearer TOKEN`. A successful mutation returns HTTP 200; an empty response is the JSON object `{}`. Failure bodies are `{"error":"message"}`. Check status codes: 400 invalid input, 401 no valid session, 403 not permitted, 404 not found/expired, 409 conflict, 413 too large, 415 wrong type, 429 rate limited. Coordinates use decimal degrees; all timestamps are UTC seconds since 1970.

`User = {id,handle,displayName}`. IDs are UUID strings. In this private build accounts use a selected handle and password; email verification, Apple sign-in and password recovery have **not** been implemented. Do not reuse a real password. Handles: 3–24 ASCII letters, numbers or underscore (case-insensitive). Display names: 1–40 printable characters. Passwords: 12–128 characters. Store bearer tokens in Keychain, not UserDefaults.

| Method/path | JSON sent | JSON received |
|---|---|---|
| POST /register | handle, displayName, password | {token,user} |
| POST /login | handle, password | {token,user} |
| GET /me | | User |
| PATCH /me | displayName | User |
| GET /me/export | | {user,friends,summaries,garage} (the requesting account's data; no credentials, live fixes or invites) |
| DELETE /session | | {} (this session is revoked) |
| DELETE /me | password | {} (account deletion, all sessions and owned rooms revoked) |
| GET /friends | | {friends:[User],incoming:[User],outgoing:[User]} |
| POST /friends/request | handle | {} |
| POST /friends/accept | id of incoming requester | {} |
| DELETE /friends/{userID} | | {} (cancel, decline or remove) |
| GET /friends/{userID}/profile | | {user,garage:[SharedVehicle]}; accepted friends only |
| GET /friends/{userID}/garage | | {vehicles:[SharedVehicle]}; same friend-only access |
| GET /me/garage | | {vehicles:[SharedVehicle]}; only records explicitly published by the owner |
| PUT /me/garage/{vehicleUUID} | label,make,model | SharedVehicle; publish or update one record |
| DELETE /me/garage/{vehicleUUID} | | {}; unpublish one record (idempotent) |
| POST /parties | {} or {name} | Party |
| GET /parties/current | | {party:Party or null} |
| GET /parties/preview/{code} | | {name,host:User,memberCount,memberNames,expiresAt}; invite holders can preview member display names, never their live locations |
| POST /parties/join | code | Party |
| GET /parties/{id} | | Party; members only |
| PUT /parties/{id}/sharing | enabled (boolean) | {} |
| PUT /parties/{id}/location | lat,lon,at | {}; requires current explicit sharing lease for the same session |
| DELETE /parties/{id}/membership | | {}; if host leaves, closes party |

`Party = {id,name,hostID,code,expiresAt,members:[{user:User,sharing:bool,location:{lat,lon,at} or null}]}`.

`SharedVehicle = {id,label,make,model}`. The UUID is scoped to its owner. `label` is 1–60 printable characters; `make` and `model` are each 0–60 printable characters after trimming. A new account has an empty shared garage. Each account can explicitly publish up to 25 entries; accepted friends can read only those entries. Pending requests, strangers, and invite-only party members who are not accepted friends cannot see a profile or garage. Never automatically sync the local garage or include VINs, plates, notes, photos, modification lists, drive routes, or other identifiers; users should avoid putting private details in the three visible fields. Edits are explicit full replacements of the shared record, independent of the local garage. A friend removal immediately prevents future reads; unpublishing removes the server copy for all friends; account deletion cascades to these records. Screenshots or independently saved copies cannot be revoked. Sharing a garage does not share location or authorize a party. This is an additive SQLite schema change; existing local accounts and summaries remain intact.

- Rooms last two hours, allow 12 accounts, and never expose a public directory. One account may belong to only one party. An unexpired eight-character code works as an invitation for another signed-in account; revoke all invites by closing the room. Treat the code like a private link. Anyone with that code can join, and newly joined members can see fresh pins already being shared in that room. Friendship is **not** permission to see a location. Conversely, removing a friend does not remove them from a party; stop sharing or leave/end the room independently if needed.
- Joining, relaunching or polling **does not** start GPS sharing. The client must present a separate affirmative action. First enable sharing, then submit a sampled, recent fix. Polling a room every 5–10 seconds gives updates; no WebSocket or guaranteed realtime delivery. Avoid using party coordinates for navigation or race decisions.
- Only the latest fix per member exists in process memory. Values older than 30 seconds disappear. The publisher lease expires after 60 seconds without a fresh publish. Old, malformed and out-of-order fixes are rejected. Signing out the publishing session cancels that lease; turning sharing off, leaving and room expiry also clear it. A server restart drops all leases and positions. On a network failure a client cannot remotely revoke instantly; stop sampling/sending locally; the server-enforced lifetimes bound remaining visibility. Screenshots or other members' copies can't be recalled.
- Never log a request body, auth header or URL on any fronting proxy. Do not enable recording of a real route during a test with strangers. Disclosure, battery and lifecycle behavior must be tested before public use.

### Optional offline summary-sync protocol

The summary-sync endpoints accept only totals the account holder elects to sync. **No route geometry, vehicle photos, speed series or private garage records.** The native client's Saved summaries screen lets a person explicitly choose and confirm one drive, review remote copies or remove them. It is manual, not automatic cloud backup. Signing out or losing connectivity must not remove local drives. A future automatic client would need separate opt-in, an outbox and conflict resolution.

| Method/path | JSON sent | JSON received |
|---|---|---|
| PUT /summaries/{driveUUID} | baseRevision, startedAt, durationS, distanceM | {id,revision,deleted:false,startedAt,durationS,distanceM} |
| DELETE /summaries/{driveUUID} | baseRevision | {id,revision,deleted:true} |
| GET /summaries?after=CURSOR | | {items:[summary or tombstone],next,more} |

Start with cursor 0. Store the returned next cursor **after** applying a page locally; limit 100 and use `more` to continue. Revisions increment per account. New records use baseRevision 0. Later writes pass the last observed revision, including after deletion. A 409 means pull server changes and let the person resolve a conflict; never silently override. If a write response was lost, pull and compare with your pending change before retrying. Only latest state per UUID is retained; this is incremental state replication, not an event-history log. Tombstones omit data and prevent stale edits from resurrecting a drive. Per-account limit: 10,000 UUIDs including tombstones. Account deletion cascades to all summaries, relationships, memberships and sessions; deleting the host ends their parties. Existing independent copies/exports or operator backups are not erased by the API.

## Limits and verification

One in-process lock serializes transactions, auth and ephemeral location changes in this single-process dev service. Passwords use salted scrypt; session tokens contain 32 random bytes, only token digests persist. Sessions expire after seven days with at most eight per account. Bounds include per-peer/per-user limits, request payload limits, origin/Host checks, timeouts and 12 concurrent request handlers. SQLite itself is **not encrypted** by this service. Protect the development machine and database. There is no claim of production-scale abuse prevention, identity validation, official Apple entitlements or security certification.

Before production: establish an owner-operated HTTPS service and verified identity flow, account recovery/abuse and moderation controls, data retention and deletion/backups policy, secure deployment and monitoring that never logs coordinates or invites, a proper async service/store and multi-instance coordination, and real two-device lifecycle/field tests. Closed-course authorization or timing, public-road racing, leaderboards and driving recommendations are intentionally **not** provided by this service.

