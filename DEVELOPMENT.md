# Working on Veloq

Use a Mac with Xcode 16 or later and an installed iPhone simulator runtime. The app targets iOS 17 and uses Apple frameworks and the system SQLite library. The Xcode project is checked in. It has no package download or project generation step.

1. Open `Veloq.xcodeproj`, select **Veloq**, choose an iPhone, and run.
2. For an iPhone connected to the Mac, select your development team under Signing & Capabilities. Choose an available bundle identifier if your team needs one. Enable Developer Mode on the phone and run from Xcode.
3. Start a drive in the foreground. Allow precise location while using the app. Pause and resume create separate route segments.

## Tests

Run `swift test` at the repository root on macOS. Command-U in Xcode runs the iPhone suite. The Core Location integration test supplies timestamped simulator coordinates after recording begins. `bash scripts/ios-check.sh` chooses an installed compact iPhone, builds Release, runs the Debug UI suite and exports screenshots. Pass `large` to run on a larger iPhone. CI publishes screenshots and the test summary under the Actions run.

For a hands-on rehearsal, open Settings in a Debug build and choose **Open isolated replay lab**. Its synthetic route includes a stationary start, movement, a low-quality fix and a signal gap. Choose **Replay a saved route** to reprocess a local drive's accepted coordinates instead. The replay supplies representative sensor uncertainties because the full raw receiver stream isn't archived. Long interruptions are shortened to nine seconds so you can watch the signal expire and recover.

Start, pause, finish and inspect the rehearsal through the regular interface. Closing the lab takes you back to your own logbook.

## Checkpoints

The main branch is the sequence of return points. Use `git log --oneline` to find one and `git switch -c inspect-checkpoint <commit>` to open it on a separate branch. Keep device exports in the ignored `local/` folder.

