#!/usr/bin/env bash
set -euo pipefail
device="$(xcrun simctl list devices available -j | python3 -c 'import json,sys; devices=json.load(sys.stdin)["devices"]; print(next(d["udid"] for os,group in sorted(devices.items(), reverse=True) if "iOS" in os for d in group if d["name"].startswith("iPhone") and "Pro Max" not in d["name"]))')"
xcrun simctl boot "$device" || xcrun simctl bootstatus "$device" -b
xcodebuild -quiet -project Veloq.xcodeproj -scheme Veloq -configuration Release -destination "id=$device" build CODE_SIGNING_ALLOWED=NO
xcodebuild -quiet -project Veloq.xcodeproj -scheme Veloq -destination "id=$device" -parallel-testing-enabled NO -resultBundlePath build/DriveFlow.xcresult test CODE_SIGNING_ALLOWED=NO
xcrun xcresulttool export attachments --path build/DriveFlow.xcresult --output-path build/screens

