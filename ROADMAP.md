# Development stages

| Stage | Outcome | Gate |
| --- | --- | --- |
| 1 · iPhone logbook | Native local recorder, instruments, garage, history, export and recovery | Simulator checks plus a reference-route test on an iPhone |
| 2 · Accounts and sync | Optional Apple/email accounts, profiles, export/deletion and conflict-aware synchronization | Local recording continues offline during an interrupted sync |
| 3 · Parties | Private friend invitations, temporary group maps and separate authorized-course sessions | Two phones join, reconnect and revoke sharing |
| 4 · Advanced telemetry | Opt-in drive detection, closed-course timing and deeper analysis | Reference timing, uncertainty bounds and platform eligibility review |
| 5 · Release and Android | Native Android, parity checks, beta distribution and store preparation | Device, privacy, performance and release reviews |

## The party invitation

From Social, **Create party** should create a private, expiring room with a sensible default name. The next screen puts **Invite** in reach of the system share sheet. A recipient opens the link, sees the host and current members, then taps **Join**. A short join code covers in-person invitations. Naming a room, choosing a destination, and selecting a vehicle stay optional.

Location sharing starts with a separate, explicit choice. The party screen always shows its state and a one-tap stop control. Leaving, expiry or revocation ends publication. Stage 3 acceptance includes timing a fresh create-and-invite attempt on two signed-in phones. Target two host actions before choosing a recipient.

Public-road group drives share position and destination. Timing belongs to authorized closed-course sessions with server-side eligibility controls. CarPlay, external receivers, subscriptions and production backend choices require separate evaluation.


## Current development checkpoint (Dec 30, 2026)

- Stage 1: Existing native logbook and garage retained. Simulator acceptance is not a substitute for actual receiver testing.
- Stage 2: Private development handle/password accounts, account export/deletion and a manually selected summary vault; no automatic backup, saved-route synchronization, Apple/email verification or recovery. Production account provisioning remains open.
- Stage 3: Private two-hour parties, join-code preview and manual join, friend requests, opt-in foreground live pins and revocation/expiry. Do not enable on a public endpoint; a two-phone test is still needed.
- Stage 4: Foreground one-trip motion trigger; pre-declared, private post-drive authorized-course timing ranges. Background automatic initial recording and certified timing remain open. No public-road racing.
- Stage 5: Optional compile-gated CarPlay logbook prototype; requires Apple-approved category/entitlement and native testing. Android, production service, App Store signing/distribution and physical-device validation remain open.