#!/usr/bin/env bash
set -euo pipefail
device="$(xcrun simctl list devices available -j | python3 scripts/choose-simulator.py "${1:-compact}")"
xcrun simctl boot "$device" || xcrun simctl bootstatus "$device" -b
xcrun simctl bootstatus "$device" -b
xcrun simctl location "$device" set 37.3317,-122.0307
xcodebuild -quiet -project Veloq.xcodeproj -scheme Veloq -configuration Release -destination "id=$device" build CODE_SIGNING_ALLOWED=NO
mkdir -p build
result="build/DriveFlow-$(date +%s).xcresult"
status=0
xcodebuild -quiet -project Veloq.xcodeproj -scheme Veloq -destination "id=$device" -parallel-testing-enabled NO -resultBundlePath "$result" test CODE_SIGNING_ALLOWED=NO || status=$?
if [[ -d "$result" ]]; then
    xcrun xcresulttool export attachments --path "$result" --output-path build/screens
    xcrun xcresulttool get test-results summary --path "$result" > build/summary.json
    cat build/summary.json
fi
exit "$status"

