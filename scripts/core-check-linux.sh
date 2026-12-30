#!/usr/bin/env bash
# Same Swift package, supplying the SQLite module that Apple's SDK already provides.
set -euo pipefail
cd "$(dirname "$0")/.."
command -v swift >/dev/null || { echo "Install Swift first." >&2; exit 1; }
inc="${SQLITE_INCLUDE_DIR:-$(pkg-config --variable=includedir sqlite3)}"
lib="${SQLITE_LIBRARY_DIR:-$(pkg-config --variable=libdir sqlite3)}"
[[ -f "$inc/sqlite3.h" && -d "$lib" ]] || { echo "Install SQLite development headers/libraries, or set SQLITE_INCLUDE_DIR and SQLITE_LIBRARY_DIR." >&2; exit 1; }
scratch="$(mktemp -d -t veloq-core.XXXXXXXX)"
trap 'rm -rf -- "$scratch"' EXIT
ln -s "$inc/sqlite3.h" "$scratch/sqlite3.h"
printf '%s\n' 'module SQLite3 [system] { header "sqlite3.h" link "sqlite3" export * }' > "$scratch/module.modulemap"
swift test --scratch-path "$scratch/build" -Xswiftc -I -Xswiftc "$scratch" -Xlinker "-L$lib" "$@"
