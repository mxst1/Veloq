#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
xcodebuild -version
export VELOQ_PACKAGE_DIR="${VELOQ_PACKAGE_DIR:-$PWD/build/SourcePackages}"
bash scripts/resolve-ios-packages.sh
export VELOQ_PACKAGES_RESOLVED=1
if [[ "${1:-compact}" == compact ]]; then
    bash scripts/check-carplay.sh
    python3 -m unittest discover -s scripts -p 'test_*.py'
fi
sdk="$(xcrun --sdk iphonesimulator --show-sdk-version)"
configuration="$(xcrun simctl list devices available -j | python3 scripts/choose-simulator.py "${1:-compact}" "$sdk" --configuration)"
read -r device_type runtime <<< "$configuration"
# Always create our own device: never change a developer's existing simulator
# location/permissions, even if their simulator happens to be running.
device="$(xcrun simctl create "Veloq QA ${1:-compact} $(date +%s)" "$device_type" "$runtime")"
if [[ ! "$device" =~ ^[[:xdigit:]]{8}-[[:xdigit:]]{4}-[[:xdigit:]]{4}-[[:xdigit:]]{4}-[[:xdigit:]]{12}$ ]]; then
    echo "Expected UUID for the newly created QA simulator; got $device" >&2
    exit 1
fi
cleanup() {
    local code=$?
    trap - EXIT
    xcrun simctl shutdown "$device" || true
    if ! xcrun simctl delete "$device"; then
        echo "Could not delete disposable Veloq QA simulator $device" >&2
        if [[ "$code" == 0 ]]; then code=1; fi
    fi
    exit "$code"
}
trap cleanup EXIT
destination="id=$device,arch=$(uname -m)"
xcodebuild -quiet -project Veloq.xcodeproj -scheme Veloq -configuration Release -destination "$destination" \
    -clonedSourcePackagesDirPath "$VELOQ_PACKAGE_DIR" -disableAutomaticPackageResolution build CODE_SIGNING_ALLOWED=NO
xcrun simctl boot "$device" || xcrun simctl bootstatus "$device" -b
xcrun simctl bootstatus "$device" -b
# Run UI automation first. The mandatory native receiver integration runs
# afterward outside XCTest, which has suppressed simulated location callbacks
# in both hosted iPhone lanes.
mkdir -p build
result="build/DriveFlow-$(date +%s).xcresult"
derived="build/DerivedData-$device"
status=0
xcodebuild -quiet -project Veloq.xcodeproj -scheme Veloq -destination "$destination" -derivedDataPath "$derived" \
    -clonedSourcePackagesDirPath "$VELOQ_PACKAGE_DIR" -disableAutomaticPackageResolution \
    -parallel-testing-enabled NO -resultBundlePath "$result" test CODE_SIGNING_ALLOWED=NO COPY_PHASE_STRIP=NO || status=$?
if [[ -d "$result" ]]; then
    xcrun xcresulttool export attachments --path "$result" --output-path build/screens
    xcrun xcresulttool get test-results summary --path "$result" > build/summary.json
    cat build/summary.json
fi
native_status=0
python3 scripts/receiver-simulation.py "$device" "$derived/Build/Products/Debug-iphonesimulator/Veloq.app" build || native_status=$?
if [[ "$status" == 0 ]]; then status="$native_status"; fi
if [[ "$status" != 0 ]]; then
    xcrun simctl spawn "$device" log show --style compact --last 20m --predicate 'subsystem == "app.veloq.logbook" AND category == "Receiver QA"'
fi
exit "$status"

