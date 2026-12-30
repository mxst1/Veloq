# Drive assists

**No setup is needed for manual recording.** The two options below are separate, one-trip choices in **Drive → Trip options**.

## Start automatically for one trip

While parked, select **Arm automatic start**, read the recording notice, and confirm. Allow location and motion if prompted. Until a start, the app listens for the device's activity classification; it does not collect a trail of pre-trip GPS fixes. Keep Veloq in the foreground with the phone unlocked. A full 12 seconds of high-confidence automotive movement is required. Walking, stationary or ambiguous signals reset this window. The watch cancels if you leave the app before it starts, after 15 minutes, or when you tap **Cancel automatic start**. Once it starts, the normal recorder, pause, end and lock-screen rules apply. The app cannot tell drivers from passengers. The option does not rearm after a restart and does not launch a terminated app.

On a real phone check both permissions separately, cancellation, foreground travel with a passenger assisting, pausing, and ending. Check that a cancelled watch never opens a drive. Motion availability and the delay in real-world vehicle classification vary by device.

## Review private practice

Before a run, parked at an authorized closed course, choose **Record a closed-course session** and confirm you have permission. This is an opt-in flag on that drive, not independent venue verification or permission to race. No live timers, public scores, or post-hoc conversion of ordinary drives. After parking, end and save. Find **History → drive → Course review**.

A trace needs at least three precise, near-stationary receiver samples spanning 1.5 seconds, then a departure clearly outside the speed uncertainty band. A gap over 1.5 seconds, segment break, absent receiver velocity or uncertainty, horizontal uncertainty above 8 m, or speed uncertainty above 1 m/s ends the candidate. The analysis brackets the launch, then the first possible and first definite 26.8224 m/s crossing. Quarter-mile review uses **402.336 m straight-line displacement** and both endpoints’ reported horizontal uncertainties. Significant turns invalidate the distance measurement; it is not a measure of distance around a circuit. An interval that cannot be narrowed to 4.5 seconds or less is suppressed. Displayed ranges are GPS estimates, not guaranteed accuracy bounds or certified timing. No interpolation over uncertain samples to fabricate hundredths.

Use a passenger-operated phone or a fixture and an independent timing reference for physical acceptance. Compare standing-start times and missing results, not just the best run. Do not perform field-timing tests on public roads.

## Regression checks

- macOS: `swift test` at the project root; `bash scripts/ios-check.sh` for the iPhone UI.
- Linux or WSL: with Swift, pkg-config, and SQLite development headers installed, `bash scripts/core-check-linux.sh` runs the same Swift package tests. This does not build the iOS app.
- The December 30 portable run passed 24 XCTest cases (7 drive assist, 10 telemetry, 3 SQLite logbook, 4 social rules) and parsed the 32 app/test Swift sources in its snapshot under Swift 6.0.3. Local records under `local/qa/2026-12-30-portable/` include the transcript and snapshot hashes. Xcode build, new UI flows, motion permissions and iPhone reference testing remain independent checks.
