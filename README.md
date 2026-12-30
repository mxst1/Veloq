# Veloq

Veloq is a private driving log for iPhone. Pick a car, record a drive, then look back at the route and the instruments together. Everything starts on the phone.

## Working on the recorder

The telemetry engine keeps meters, seconds and meters per second all the way to the display. Missing measurements stay missing. A tunnel or a pause leaves a break in the route.

The first checkpoint contains the sensor filter and SQLite logbook. On a Mac with Swift 5.9 or later, run `swift test` from this directory to exercise both.

