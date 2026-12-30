#!/usr/bin/env bash
# Compile the optional source against Apple's actual SDK without enabling
# CarPlay, provisioning a device, publishing, or changing the checked-in plist.
set -euo pipefail
cd "$(dirname "$0")/.."
if ! command -v xcodebuild >/dev/null; then
  echo 'The optional CarPlay source check needs macOS and Xcode.' >&2
  exit 2
fi
xcodebuild -quiet -project Veloq.xcodeproj -scheme Veloq -configuration Debug \
  -destination 'generic/platform=iOS Simulator' \
  'OTHER_SWIFT_FLAGS=$(inherited) -D VELOQ_CARPLAY' CODE_SIGNING_ALLOWED=NO build
printf '%s\n' 'Optional source compiled for Simulator. Entitlement, actual scene connection and hardware are NOT verified.'
