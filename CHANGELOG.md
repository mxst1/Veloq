# Changes
## Development checkpoint — expanded iPhone features

- Added default-off local Drive Status Live Activity for recording status, elapsed time, and last measured distance on supported iPhone/iOS 26 CarPlay surfaces. No full CarPlay template entitlement, push notifications, App Groups or new service. Embedded widget extension requires device signing and parked hardware acceptance.

- Remade Garage with private vehicle profiles, local photos, customizable specifications, manual odometer readings, per-vehicle drive history and retrospective milestones, and dated maintenance logs. Existing vehicle IDs and trips remain; no new cloud data or upload routes.

- Added private driver progression calculated from valid saved trips, monthly totals, vehicle breakdowns and fixed retrospective milestones without speed awards, streaks or live challenges.
- Added saved-drive recap cards and an image export preview. Route shape, calendar date and vehicle are optional and hidden for each new share; no automatic posting.
- Added optional private development accounts, friends, expiring invite-code parties and explicit foreground location sharing with a server-enforced expiry.
- Expanded Crew with friends-only profile access, explicit shared vehicle labels, party and sharing controls, and two-account social contract tests.
- Added selective summary vault, export and deletion; no automatic route or photo uploads.
- Added one-trip motion detection and private post-drive authorized-course estimates with receiver uncertainty; the manual recorder remains the default.
- Refined map preferences and accessibility while retaining existing appearance settings.
- Added a guarded CarPlay logbook prototype that is not enabled in regular iPhone builds.
- Added service integration tests and expanded native test coverage. Native execution of the new source and physical-device checks remain release gates.

## 0.1 · Local iPhone logbook

- Added a timestamped GPS processing pipeline and a transactional SQLite logbook with interrupted-session recovery.
- Built the Apex instrument panel, Pure and Pulse appearances, three gauge layouts and configurable widgets.
- Added manual recording, route history with sample inspection and replay, GPX/CSV export, and a photo garage.
- Added local driver statistics, daily-capped participation XP, and an isolated Debug replay lab.
- Added macOS core checks and an iPhone simulator workflow. Field calibration and battery measurements are pending.

