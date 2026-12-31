#!/usr/bin/env bash
# Resolve only the app's pinned iOS dependency. The VeloqCore Swift package
# remains independent of MapLibre and can still be tested without an iOS SDK.
set -euo pipefail
cd "$(dirname "$0")/.."
packages="${VELOQ_PACKAGE_DIR:-$PWD/build/SourcePackages}"
# Xcode's synchronized groups include every Swift source within each target.
# The Swift driver requires unique basenames, even in different subfolders.
python3 - <<'PY'
from pathlib import Path

for target in (Path("Veloq"), Path("Tests/UI")):
    seen = {}
    for path in sorted(target.rglob("*.swift")):
        key = path.name.casefold()
        if key in seen:
            raise SystemExit(f"Duplicate Swift basename in {target}: {seen[key]} and {path}")
        seen[key] = path
    print(f"{target}: {len(seen)} unique Swift source basenames.")
PY
python3 scripts/check-maplibre-package.py
xcodebuild -quiet -resolvePackageDependencies -project Veloq.xcodeproj -scheme Veloq \
  -clonedSourcePackagesDirPath "$packages"
python3 scripts/check-maplibre-package.py "$packages"
