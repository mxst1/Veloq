# Veloq

Veloq is a private driving log for iPhone. Pick a car, tap **Start drive**, and put the phone in its mount. After you park, scrub through the route to see what the instruments recorded at each point.

## In the driver's seat

The Apex dashboard pairs a carbon dial with a crimson index. Prefer a quieter panel? Choose Pure, switch to the digital readout, and leave just distance and elapsed time on screen. Each layout uses the same recorder.

The speedometer reads GPS velocity when the receiver gives a usable accuracy estimate. It shows a dash when it cannot support a reading. A tunnel or a pause leaves a break in the route. In History you can inspect individual samples, switch the map between speed, elevation, acceleration and braking, or export a route as GPX or CSV.

Choose Midnight (the default look), minimal black-and-white Mono, or purple Pulse for the map. These Veloq styles use native MapLibre rendering with OpenFreeMap/OpenStreetMap data, once you confirm that provider. Customize the live route accent and line weight separately from the instruments. History's measurement colors stay meaningful. The original Apple Maps appearances remain available, and previous Apple choices survive upgrades. Selecting an Apple appearance or disabling OpenFreeMap stops custom tile requests; Apple Maps is also the fallback when the custom map cannot be shown. Map services need network access for uncached detail; your recording and saved trip measurements do not.

Each car has its own log. A nickname is enough to get started. Add the year, drivetrain, modifications and a photo whenever you like.

## More than the logbook

Trip options can arm one foreground, motion-triggered recording or open a private, pre-declared authorized-course session. Course review displays uncertainty ranges after recording, never live timing or road-racing comparisons.

Social is optional. Run the private development service in `server/` to try accounts, friend requests, temporary group parties and explicitly opted-in live position sharing. The local recorder needs no server. A separate vault lets you upload selected summaries (date, duration and distance only); it does not upload GPS routes or restore the local logbook.

## Run it

Open `Veloq.xcodeproj` in Xcode 16 or later, choose the Veloq scheme and an iPhone running iOS 17 or later. The first native build resolves the pinned MapLibre iOS 7.2.0 package (roughly 167 MB including device and simulator slices); no map API key is required. The simulator can run the interface. For real telemetry, select your signing team and run on your iPhone.

Run `swift test` on macOS for the sensor filter and SQLite logbook. Run `bash scripts/ios-check.sh` for the simulator checks. Debug builds include a replay lab under Settings that writes to a separate temporary database.

## Project status

This is the local-first iPhone app plus a private development social service. Device calibration, locked-screen endurance, battery testing, native regression testing of the new features and two-phone network acceptance are still open. The optional CarPlay prototype is not enabled and requires Apple approval; no public service or Android build is included. [Roadmap](ROADMAP.md) · [Field tests](TESTING.md)

For implementation details, see the [recorder architecture](ARCHITECTURE.md), [drive assists](DRIVE-ASSISTS.md), [development notes](DEVELOPMENT.md), [privacy notes](PRIVACY.md), [private service](server/README.md) and [change log](CHANGELOG.md).


## Dec. 30 verification

Portable Swift 6.0.3/SQLite: 24 XCTest cases passed, and all 32 Swift source/test files syntax-parsed. Private development service: ten real loopback HTTP integration tests passed. Simulator selector tooling: four tests passed. These checks do not establish successful Apple SDK compilation, simulator UI execution, signed iPhone installation, physical GPS accuracy or two-device operation. The next gate is a native macOS CI/Xcode run.
