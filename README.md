# Veloq

Veloq is a private driving log for iPhone. Pick a car, tap **Start drive**, and put the phone in its mount. After you park, scrub through the route to see what the instruments recorded at each point.

## In the driver's seat

The Apex dashboard pairs a carbon dial with a crimson index. Prefer a quieter panel? Choose Pure, switch to the digital readout, and leave just distance and elapsed time on screen. Each layout uses the same recorder.

The speedometer reads GPS velocity when the receiver gives a usable accuracy estimate. It shows a dash when it cannot support a reading. A tunnel or a pause leaves a break in the route. In History you can inspect individual samples, switch the map between speed, elevation, acceleration and braking, or export a route as GPX or CSV.

Choose Midnight (the default look), minimal black-and-white Mono, or purple Pulse for the map. These Veloq styles use native MapLibre rendering with OpenFreeMap/OpenStreetMap data, once you confirm that provider. Customize the live route accent and line weight separately from the instruments. History's measurement colors stay meaningful. The original Apple Maps appearances remain available, and previous Apple choices survive upgrades. Selecting an Apple appearance or disabling OpenFreeMap stops custom tile requests; Apple Maps is also the fallback when the custom map cannot be shown. Map services need network access for uncached detail; your recording and saved trip measurements do not.

Garage 2.0 gives each car its own profile: a local photo, nickname, appearance and specifications, custom spec rows, private notes and a manually entered odometer. Its recorded distance, drive timeline and retrospective milestones come only from that vehicle's saved trips, not the odometer reading. Add dated maintenance records and optional service odometer readings. All these details stay on this device; the existing explicit Crew vehicle card still shares only the chosen label, make and model. Removing a vehicle removes its profile and maintenance entries but preserves its saved trips and historic vehicle identity.

Driver record brings your saved trips together: lifetime and monthly totals, vehicle-by-vehicle history, and retrospective milestones. Levels reflect a fixed set of existing logbook milestones, not speed or acceleration; there are no daily streaks, rankings or live challenges. Empty and invalid recordings stay in History without contributing progress.

Open a saved drive for its recap and recorded-route timeline. The **Share drive recap** button makes a local image preview with distance, elapsed time and measured ascent. Date, vehicle name and unlabeled route shape are each off by default, and title, notes and speed never appear in the image. A route outline can still disclose familiar locations. Nothing is sent until you choose an action in iOS sharing.

## More than the logbook

Trip options can arm one foreground, motion-triggered recording or open a private, pre-declared authorized-course session. Course review displays uncertainty ranges after recording, never live timing or road-racing comparisons.

Social is optional. Crew supports accounts, friend requests, temporary group parties, explicitly opted-in live position sharing and friends-only access to vehicle labels you choose to publish. The invite-only hosted beta uses organizer-provisioned Supabase Auth accounts and the authenticated social API described in [two-phone beta setup](SOCIAL-BETA.md). Self-registration is disabled; a future email-confirmed signup flow is a separate opt-in build configuration. The existing private Python service in `server/` is a separate self-hosted development option, with its own accounts. The local recorder needs neither. A separate vault lets you upload selected summaries (date, duration and distance only); it does not upload GPS routes or restore the local logbook.

## Run it

Open `Veloq.xcodeproj` in Xcode 16 or later, choose the Veloq scheme and an iPhone running iOS 17 or later. The first native build resolves the pinned MapLibre iOS 7.2.0 package (roughly 167 MB including device and simulator slices); no map API key is required. The simulator can run the interface. For real telemetry, select your signing team and run on your iPhone.

Run `swift test` on macOS for the sensor filter and SQLite logbook. Run `bash scripts/ios-check.sh` for the simulator checks. Debug builds include a replay lab under Settings that writes to a separate temporary database.

## Project status

This is the local-first iPhone app plus a managed private social beta and a separate self-hosted development service. Device calibration, locked-screen endurance, battery testing, native regression testing of the new features and two-phone network acceptance are still open. The independent full CarPlay template app remains disabled and requires Apple approval; the opt-in Drive Status Live Activity is included for compatible iOS releases, subject to device signing and testing; no general-public launch or Android build is included. [Roadmap](ROADMAP.md) · [Field tests](TESTING.md)

For implementation details, see the [recorder architecture](ARCHITECTURE.md), [drive assists](DRIVE-ASSISTS.md), [development notes](DEVELOPMENT.md), [privacy notes](PRIVACY.md), [private service](server/README.md) and [change log](CHANGELOG.md).


## Dec. 30 verification

The map-customization checkpoint (`b80649ef`, checks run 52877104541) passed 35 native core tests, 10 private server tests, the Apple SDK build and all 14 compact/large simulator UI tests, including the offline MapLibre render fixture. The mandatory native GPS receiver checks did not pass on either hosted simulator; diagnostic Apple location clients also failed to produce sustained moving fixes. The separate unsigned iPhone device build succeeded (run 52877104443), but installation and physical GPS performance remain unverified. Progression and drive recap changes require a fresh native core, UI and device build; see [field tests](TESTING.md).

## Drive Status on iPhone and CarPlay

In Settings, turn on **Drive status in CarPlay** before you start or resume an ordinary drive while parked. The opt-in Live Activity includes recording status, elapsed time and the latest recorded distance (not live speed). iOS 26 automatically presents supported Live Activities in CarPlay; iOS 17+ can show the Lock Screen and Dynamic Island presentations. Pause, finish or turn the setting off to dismiss it. No route, car identity, account or performance information enters the card. iOS controls whether and when a Live Activity appears; an update can be delayed. A full CarPlay app or static garage widget is not included. The embedded WidgetKit extension must be individually signed alongside the app; free personal-team signing with a Windows sideloader and real CarPlay presentation need verification on a compatible phone/vehicle. See [Apple's CarPlay developer guidance](https://developer.apple.com/videos/play/wwdc2025/216/).
