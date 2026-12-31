# Working on Veloq

Use a Mac with Xcode 16 or later and an installed iPhone simulator runtime. The app targets iOS 17 and uses Apple frameworks, the system SQLite library, and MapLibre Native for its optional custom map renderer. The Xcode project is checked in. No project generation is required. The first native build needs network access to resolve the official MapLibre 7.2.0 binary package (approximately 167 MB, including simulator and device slices). `bash scripts/resolve-ios-packages.sh` verifies the checked-in package pin and upstream binary checksum. Standalone `swift test` for VeloqCore does not download the iPhone map SDK.

MapLibre itself is a BSD-2-Clause library, not a map tile subscription. The SDK's original redistribution notice is at `Veloq/Resources/MapLibre-LICENSE.txt` and is bundled in the app. See the [pinned immutable release](https://github.com/maplibre/maplibre-gl-native-distribution/releases/tag/7.2.0). The SDK's device slice requires iOS 15.5, below Veloq's iOS 17 deployment target. Map tiles and basemap attribution have separate terms; retain visible provider/data credit and do not assume that the SDK license authorizes a particular tile service.

1. Open `Veloq.xcodeproj`, select **Veloq**, choose an iPhone, and run.
2. For an iPhone connected to the Mac, select your development team under Signing & Capabilities. Choose an available bundle identifier if your team needs one. Enable Developer Mode on the phone and run from Xcode.
3. Start a drive in the foreground. Allow precise location while using the app. Pause and resume create separate route segments.

## Tests

On macOS with Xcode, run these commands from the repository root. Simulator signing isn't required. Pick an installed iOS runtime supported by your Xcode, iOS 17 or newer.

```sh
swift test
bash scripts/ios-check.sh compact
bash scripts/ios-check.sh large
```

Both lanes compile Release, run the Debug UI suite on a disposable simulator, and export screenshots and a summary to `build/`. The compact lane also compiles the optional CarPlay source and tests simulator selection. A separate **mandatory native receiver check** runs outside XCTest because the hosted simulator delivered no Core Location callbacks during XCTest, even when its location route command succeeded. It launches the Debug simulator app with an explicitly isolated test logbook, pre-grants location permission on that disposable simulator, and starts CoreSimulator's 20 m/s route before app launch to establish the simulator location provider. Veloq still rejects points dated before the normal Recorder began. The check requires a fresh 70–74 km/h indicated speed, moving samples, distance, and an independently verified finished SQLite route. Its result is `build/native-receiver.json`; errors include separate Core Location diagnostics. No application-side sensor injection or success-by-default is used. The script owns and removes its temporary simulator; it does not change your everyday simulator's location.

If an authorized native recording produces no usable live route, the script additionally launches a fresh Debug-only, isolated foreground diagnostic view with no MapKit or background/motion session. It compares a standalone `CLLocationManager` with Apple's modern `CLLocationUpdate` stream and records actual distinct fresh fixes and diagnostics to `build/native-receiver-probe.json`. **This investigation never turns a failed receiver gate into a pass.**

For the full suite, use the script. In Xcode, testing replay, denial, settings or social flows manually does not require a simulated route. The UI suite still tests the saved-route scrubber. A failure in the native receiver check is not a successful location measurement. [Apple's testing guidance](https://developer.apple.com/documentation/xcode/simulating-location-in-tests).

## If you're developing on Windows

* **Today, on the PC:** with Python 3.11+ run `python -m unittest discover -s scripts -p "test_*.py"` and `python -m unittest discover -s server -v`. These check tooling and the companion service; neither is an iPhone build. See [server setup](server/README.md) to run the service locally.
* **See the actual app:** copy the entire working tree (including newly added source files) to a Mac with [compatible Xcode](https://developer.apple.com/xcode/system-requirements/) or use an authorized macOS build runner. Apple's iOS Simulator does not run natively in Windows or Linux. The checked-in GitHub workflow tests the commit it checks out; a re-run or manual dispatch of a previous revision does **not** test your unpushed working tree. Its screenshots and test summaries are not installable apps.
* **Run on your iPhone:** from the Mac, pair the iPhone with Xcode, enable Developer Mode and select that phone as the run destination. A free Personal Team can provision ordinary personal-device tests for limited periods. Distribution through TestFlight needs an enrolled Apple Developer Program team. Simulator builds cannot be installed on an iPhone. [Apple account differences](https://developer.apple.com/help/account/basics/about-your-developer-account/).

## CarPlay: separate, approval-gated build

The ordinary iPhone build does not advertise CarPlay. The prototype in `Veloq/Platform/CarPlayLogbook.swift` only displays trip-recording status or a saved trip's date, distance and duration as an Apple information template. It does not request location, show a live performance dashboard, or control the recorder. No entitlement, provisioning profile, or scene manifest is enabled by this repository.

1. Run `bash scripts/check-carplay.sh` on a Mac to catch SDK/type errors. This builds optional code without registering a CarPlay scene or signing a device. It is not an entitlement or a connection test.
2. An enrolled team must [request the appropriate CarPlay entitlement](https://developer.apple.com/documentation/carplay/preparing-your-ios-app-for-carplay-development) for the actual use case. [Driving task](https://developer.apple.com/documentation/carplay/driving-task) eligibility and the allowed templates are Apple's decision. No approval is assumed.
3. Only if approved: create a separate configuration with the team's provisioned entitlement and `VELOQ_CARPLAY` in Swift Active Compilation Conditions. Keep the iPhone scene. In the optional configuration's `UIApplicationSceneManifest`, enable multiple scenes and add `CPTemplateApplicationSceneSessionRoleApplication` under `UISceneConfigurations`. The array's dictionary uses `UISceneConfigurationName = Veloq logbook`, `UISceneClassName = CPTemplateApplicationScene` and `UISceneDelegateClassName = $(PRODUCT_MODULE_NAME).CarPlayLogbookScene`. [Apple scene configuration](https://developer.apple.com/documentation/carplay/building-your-apps-initial-carplay-interface).
4. With the authorized build, [connect Apple's CarPlay Simulator](https://developer.apple.com/documentation/carplay/testing-your-app-in-carplay-simulator), then test connection, disconnection and relaunch with the real iPhone and a **parked** compatible car. Verify phone and head unit show the same single session. A compile check, a simulator screenshot, and a real head-unit test answer three different questions.

For a hands-on rehearsal, open Settings in a Debug build and choose **Open isolated replay lab**. Its synthetic route includes a stationary start, movement, a low-quality fix and a signal gap. Choose **Replay a saved route** to reprocess a local drive's accepted coordinates instead. The replay supplies representative sensor uncertainties because the full raw receiver stream isn't archived. Long interruptions are shortened to nine seconds so you can watch the signal expire and recover.

Start, pause, finish and inspect the rehearsal through the regular interface. Closing the lab takes you back to your own logbook.

## Checkpoints

The main branch is the sequence of return points. Use `git log --oneline` to find one and `git switch -c inspect-checkpoint <commit>` to open it on a separate branch. Keep device exports in the ignored `local/` folder.

