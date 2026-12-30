# Inside the recorder

`Veloq/Core` builds as a Swift package for tests and as part of the iPhone app. The core works in SI units. Core Location, Core Motion, MapKit, Charts, and SwiftUI stay on the iOS side of that boundary.

## From a fix to a number

1. `Recorder` receives timestamped Core Location fixes in delivery order. It ignores samples from before the current start or resume.
2. `TelemetryEngine` checks the timestamp, position, uncertainty, and displacement. Its working range is 35 m of horizontal uncertainty, 3 m/s of speed uncertainty, and a maximum supported speed of 85 m/s. These are initial tuning choices for road driving.
3. Receiver speed takes priority. If it is unavailable, a displacement outside the combined error radius can support a position estimate. Unknown speed is represented by an optional. A valid reading below 1.2 m/s enters the stationary band. This deliberately trades some sensitivity to creeping traffic for less parked drift.
4. The odometer integrates accepted geographic chords after they clear the error radius. Moving time counts intervals with evidence of motion. Heading needs a valid course and uncertainty. Ascent uses a 5 m deadband and usable vertical accuracy. A gap over eight seconds begins a new route segment.
5. Longitudinal acceleration comes from consecutive receiver speeds. Lateral acceleration uses heading change and mean speed. Gravity-compensated motion magnitude and rotation can suppress inconsistent estimates without assuming a phone orientation. These values describe an interval between GPS fixes. Phone movement, course error, and mounting can still affect them.
6. Display speed uses a time-based filter with a 0.65-second time constant. Peak and the saved chart use accepted instantaneous values. After eight seconds without a usable fix the live display clears.

## Storage and recovery

SQLite stores summaries, ordered point payloads, and vehicles. Only one drive may be active. A point insert and its summary update commit in one transaction. The route index serves one drive at a time. The history list reads summaries without loading sample arrays. WAL permits recovery of committed transactions after interruption.

A five-second heartbeat checkpoints active duration while callbacks can run. The recorder also checkpoints on background entry and each accepted fix. Reopening an unfinished session leaves it paused at the last durable checkpoint. Explicit resume advances the segment number. A historical vehicle name survives garage edits and removal.

`PRAGMA user_version` sequences schema migrations inside one transaction. Unknown newer schemas fail closed. Preferences use a separate versioned UserDefaults key. Statistics and milestones are computed from the saved log, so editing or deleting a drive cannot leave a stale aggregate.

## Interface

Home, Drive, History and Garage share one recorder. Theme, tint, dial layout and units affect presentation. A live map appends route blocks. The history map groups consecutive samples by metric band and segment. Both maps use the same coordinates as exports; playback follows the timestamps at eight times recorded speed.

The Debug replay lab owns a separate database and preference suite. Release builds exclude the source of synthetic locations and the lab entry point.

