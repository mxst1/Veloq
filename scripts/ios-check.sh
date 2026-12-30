#!/usr/bin/env bash
set -euo pipefail
xcodebuild -version
sdk="$(xcrun --sdk iphonesimulator --show-sdk-version)"
device="$(xcrun simctl list devices available -j | python3 scripts/choose-simulator.py "${1:-compact}" "$sdk")"
destination="id=$device,arch=$(uname -m)"
xcodebuild -quiet -project Veloq.xcodeproj -scheme Veloq -configuration Release -destination "$destination" build CODE_SIGNING_ALLOWED=NO
xcrun simctl boot "$device" || xcrun simctl bootstatus "$device" -b
xcrun simctl bootstatus "$device" -b
# Continuous fresh fixes from CoreSimulator exercise the app's real location delegate.
xcrun simctl location "$device" start --speed=20 --interval=1 37.3317,-122.0307 37.3317,-121.6500
trap 'xcrun simctl location "$device" clear' EXIT
mkdir -p build
result="build/DriveFlow-$(date +%s).xcresult"
status=0
xcodebuild -quiet -project Veloq.xcodeproj -scheme Veloq -destination "$destination" -parallel-testing-enabled NO -resultBundlePath "$result" test CODE_SIGNING_ALLOWED=NO COPY_PHASE_STRIP=NO || status=$?
if [[ -d "$result" ]]; then
    xcrun xcresulttool export attachments --path "$result" --output-path build/screens
    xcrun xcresulttool get test-results summary --path "$result" > build/summary.json
    cat build/summary.json
fi
if [[ "$status" != 0 ]]; then
    xcrun simctl spawn "$device" log show --style compact --last 20m --predicate 'subsystem == "app.veloq.logbook" AND category == "Receiver QA"'
fi
exit "$status"

