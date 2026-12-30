# Veloq

Veloq is a private driving log for iPhone. Pick a car, tap **Start drive**, and put the phone in its mount. After you park, scrub through the route to see what the instruments recorded at each point.

## In the driver's seat

The Apex dashboard pairs a carbon dial with a crimson index. Prefer a quieter panel? Choose Pure, switch to the digital readout, and leave just distance and elapsed time on screen. Each layout uses the same recorder.

The speedometer reads GPS velocity when the receiver gives a usable accuracy estimate. It shows a dash when it cannot support a reading. A tunnel or a pause leaves a break in the route. In History you can inspect individual samples, switch the map between speed, elevation, acceleration and braking, or export a route as GPX or CSV.

Each car has its own log. A nickname is enough to get started. Add the year, drivetrain, modifications and a photo whenever you like.

## Run it

Open `Veloq.xcodeproj` in Xcode 16 or later, choose the Veloq scheme and an iPhone running iOS 17 or later. The simulator can run the interface. For real telemetry, select your signing team and run on your iPhone.

Run `swift test` on macOS for the sensor filter and SQLite logbook. Run `bash scripts/ios-check.sh` for the simulator checks. Debug builds include a replay lab under Settings that writes to a separate temporary database.

## Project status

This is the local-first iPhone stage. Device calibration, locked-screen endurance, and battery testing are still open. The next stages cover optional accounts and temporary driving parties. [Roadmap](ROADMAP.md) · [Field tests](TESTING.md)

For implementation details, see the [recorder architecture](ARCHITECTURE.md), [development notes](DEVELOPMENT.md), [privacy notes](PRIVACY.md) and [change log](CHANGELOG.md).

