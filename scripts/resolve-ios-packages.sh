#!/usr/bin/env bash
# Resolve only the app's pinned iOS dependency. The VeloqCore Swift package
# remains independent of MapLibre and can still be tested without an iOS SDK.
set -euo pipefail
cd "$(dirname "$0")/.."
packages="${VELOQ_PACKAGE_DIR:-$PWD/build/SourcePackages}"
python3 scripts/check-maplibre-package.py
xcodebuild -quiet -resolvePackageDependencies -project Veloq.xcodeproj -scheme Veloq \
  -clonedSourcePackagesDirPath "$packages"
python3 scripts/check-maplibre-package.py "$packages"
