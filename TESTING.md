# How to check a drive

## Automated checks

The Swift package includes a two-hour trace at 20 m/s. Its expected totals are 144 km and 7,200 moving seconds. Shorter fixtures cover irregular sample times, parked drift, implausible jumps, invalid accuracy, stale timestamps, velocity fallback, GPS loss, motion confidence, pause accounting, unit conversion and participation XP.

Database tests reopen a live session, migrate an existing drive, reject a newer schema and verify cascading deletion. One test forces the point insert to fail after the summary update. Reading the record must show the original distance and point count.

The iPhone scheme exercises the production interface with a Debug-only isolated data store. A first test uses the replay lab to record, pause, resume, save and inspect a drive, including the history route scrubber. The suite also restarts an interrupted drive; explicitly denies location permission and verifies standby, empty history, and continued denial after relaunch; changes themes; checks map preferences across relaunch and reset; and inspects the garage. The workflow builds Release separately and saves screenshots as XCTest attachments.

Progression and recap coverage must run on both compact and large simulator lanes. The new core tests exercise valid finished records, unit-independent milestones, UTC day/month boundaries, vehicle identity and reconciliation after deletion, plus the minimal share payload, independent privacy options and segmented relative route geometry. The new UI flows inspect progression against isolated saved records, then record a replay drive, open its recap, verify default and opted-in image previews, reopen with all options off, scrub the saved route and verify it after relaunch. Review the `recap-summary`, `recap-share-private-default`, `recap-share-opted-in` and `recap-saved-timeline` screenshots. These expectations are not evidence of a passing run until executed on native CI.

Both simulator lanes additionally run a mandatory native receiver check outside XCTest, after the UI suite exits. Only Apple's CoreSimulator generates locations; the app's ordinary manual-start, GPS filter and finish paths run in a uniquely isolated test database on a disposable simulator. Require a fresh 70–74 km/h indicated speed with at least four accepted points and 30 m distance, at least two different stored moving coordinates around 20 m/s, and independent read-only SQLite verification of all samples and the saved drive. No usable receiver updates means failure, not a pass. See [development instructions](DEVELOPMENT.md) for the commands.

### Map and accessibility pass

1. Use the isolated replay lab. While parked before playback, choose Wide and **Bold route line** in Settings; do not change the regular logbook's preferences. During replay, the live map should follow at wider framing. Pan, allow the next fix, then use Recenter. It must keep the panned position until you ask to follow again.
2. Record at least two segments and save the rehearsal. In History, switch trace metrics and scrub. The selected sample text and marker should agree, and the pause must not appear as a connecting line. Switch flat and Perspective basemaps; the *saved* route should change pitch, not only its background color.
3. Turn on iOS **Differentiate Without Color**, **Increase Contrast**, and **Reduce Motion**. Low/medium/high history readings should remain distinguishable by line weight; unavailable readings use a dashed line. Check the selected value aloud with VoiceOver and that recentering doesn't animate when Reduce Motion is on. Turn these controls back to the tester's original values afterward.
4. With a private fixture crossing longitude +180/-180, verify History frames the crossing locally, not the whole world. Do not use a real home location in a test screenshot.

### Progression and recap acceptance (parked)

1. In an isolated logbook, compare lifetime/month totals and vehicle counts against known valid saved drive records. Empty sessions must not unlock milestones. Change distance units, relaunch, remove a vehicle, then delete one of its trips: verify the totals and milestones reconcile from remaining records, with archived vehicle history retained until its records are removed.
2. Open a finished drive. Check distance, elapsed/moving time, ascent and neutral recorded speed/braking against the saved data; switch measurement color, pause/play and scrub the timeline. Missing measurements must remain unavailable rather than fabricated. Verify the control target and labels with largest Dynamic Type, VoiceOver and high contrast.
3. Open Share drive recap. On a real iPhone verify the visible image and the image received via the system share sheet (for example Save Image, then inspect it locally and delete the disposable copy). Default: no route, date, vehicle, private title/notes, speed, coordinates, map labels or raw track data. Toggle each option individually, and check that only that option appears; route shape may still reveal location. Dismiss and reopen: every option is off again. Cancel the system share and confirm no content is posted. No third-party recipient is necessary for this test.
4. On compact and large screens, verify the image is legible and the share options are reachable by scrolling. Repeat with airplane mode: image rendering and sharing to a local destination must not require a map tile or network request. Use a dummy route, never expose a test driver's home location.

### Garage 2.0 acceptance (parked)

- Upgrade a disposable v2 logbook populated with a vehicle, photo and assigned trip; verify the same UUID, photo, details, history and active selection remain. Add custom specs, private notes and a manual odometer. Change units and confirm the reading converts without changing GPS-recorded mileage. Add, edit and remove service records for one vehicle; relaunch and verify the other vehicle's profile and history are untouched.
- Test compact/large layouts and empty and populated garages; select the second car and edit/service the first without changing selection. Confirm removing a vehicle explicitly removes its profile/photo/maintenance while keeping saved trips. Test photo import/replacement with a large disposable image; new stored images must be downsampled and at most 1 MiB, never uploaded.
- Core tests exercise the legacy payload and transactional writes, failed storage rollback, stale profile copy preserving service history, photo limit with old-photo preservation, scoped deterministic milestones and no new fields in social cards or recap payloads. Use the isolated simulator fixture and actual native CI; these expectations are not a passing-run claim. Review screenshots and verify no automatic cloud upload; optional Crew publication and GPS/phone field checks remain separate.

### Crew and group drive acceptance

Run the private Python integration suite for its existing contract and v1 database migration, and the separate Supabase schema/authorization/concurrency suite for the managed service. Check the actual hosted 30-second cleanup job is active and successful before allowing location sharing; synthetic SQL tests alone do not establish live Auth/HTTP gateway behavior. Review isolated signed-in Crew, invite-only hosted sign-in and optional future email-confirmed signup/profile UI fixtures without real accounts or network data. To test real devices with organizer-provisioned accounts, follow [private two-phone beta](SOCIAL-BETA.md). These fixtures and server tests do not establish physical cross-device connectivity.

### Release evidence, not assumptions

Keep the revision and run number with each result: Xcode SDK typecheck, compact/large simulator UI results, signed iPhone field test and optional CarPlay test are separate gates. The optional CarPlay source compile in the compact lane does **not** attest to entitlement, runtime connection or device accuracy. Verify private social sharing with two consenting test accounts/devices and an explicitly configured HTTPS service; a local loopback service test alone does not verify that deployment.

## Device acceptance

A simulator exercises the pipeline with controlled inputs. Real GPS error depends on the receiver, mounting position, surroundings and iOS delivery cadence. Road accuracy, endurance, and locked-screen recording are pending physical-device validation.

| Check | Procedure | Record |
| --- | --- | --- |
| Parked drift | Leave a mounted phone still for ten minutes under open sky, then repeat near tall buildings. | Odometer change, displayed speed distribution, accuracy range |
| Reference route | Use a passenger-operated phone and an independent timestamped reference receiver on a known route. Include stops and turns. | Time-aligned speed error, distance error, peak lag and route deviations |
| GPS loss | Include a covered section. Inspect both the map and GPX afterward. | Gap duration, segment boundaries and resumed fix quality |
| Screen locked | Start in the foreground, lock for at least 20 minutes, then finish. Repeat in airplane mode with location enabled. | Missing points, duration, battery change and exported distance |
| Interruption | Background, terminate, relaunch, resume and save. | Last committed point and the absence of distance across the interruption |
| Motion | Compare mounted and handheld phone runs with a passenger operating the device. | Missing estimates, spurious braking and sign of lateral estimates |

Initial acceptance targets under open sky are at most 10 m of parked distance in ten minutes, route length within 2% of a reference route at least 5 km long, and steady-speed absolute error within 5 km/h for 95% of aligned samples. These are field-test targets. Record the proportion of missing samples separately so that dropping difficult readings cannot make a run look more accurate.

For each run, note the iPhone model, iOS version, mounting position, start/end times and reference instrument. Keep routes private. Check the reference receiver's own uncertainty before interpreting a difference.


## Drive Status Live Activity (iOS 26 CarPlay)

Automated checks validate legacy default-off consent, eligible ordinary recording, stale/paused elapsed behavior, units, invalid input, rate limits, exclusion of sensitive fields, settings toggle, and embedding a correct device WidgetKit extension without provisioning. These do not demonstrate installation or rendering on a physical CarPlay display. Sign the containing app and embedded extension together (preserve your existing app bundle identity so your logbook stays installed). While parked on iOS 26: enable Live Activities in the system if necessary; enable Veloq Settings → Drive status in CarPlay; start an ordinary recording and check the Lock Screen/Dynamic Island, then CarPlay Dashboard. Verify elapsed advances, distance is labelled latest recorded, pausing/finishing/disabling clears the card, and no routes, speeds or vehicle identity appear. Verify that without the toggle nothing is displayed, and that stale status is visible if updates stop. Do not attempt to interact with the phone while driving. A sideloader stripping the widget extension or failing provisioning is an installation blocker, not evidence CarPlay works. No dedicated CarPlay entitlement is requested by this Live Activity.
