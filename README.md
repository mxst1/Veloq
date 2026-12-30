# Veloq

Veloq is a private driving log for iPhone. Pick a car, record a drive, then look back at the route and the instruments together. Everything starts on the phone.

## Working on the recorder

The telemetry engine keeps meters, seconds and meters per second all the way to the display. Missing measurements stay missing. A tunnel or a pause leaves a break in the route.

Open `Veloq.xcodeproj` in Xcode 16 or later, choose the Veloq scheme and an iPhone running iOS 17 or later. The simulator can run the interface. For real telemetry, select your signing team and run on your iPhone.

Run `swift test` on macOS for the sensor filter and SQLite logbook. Run the Veloq scheme’s tests in Xcode for the recording flow. Debug builds include a replay lab under Settings that writes to a separate temporary database.

