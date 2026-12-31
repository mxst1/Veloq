"""Fail if the official iOS SPM dependency has drifted from the reviewed pin."""
import json
from pathlib import Path
import sys

VERSION = "7.2.0"
REVISION = "abce5b1918a21810d28af9bb925a4f7636f026cc"
CHECKSUM = "9c46aad2afedfb1fc55f2903508498f045ba45b70f84d2850897ff2b01b995e0"
IDENTITY = "maplibre-gl-native-distribution"
LOCATION = "https://github.com/maplibre/" + IDENTITY
XCFRAMEWORK_URL = (
    "https://github.com/maplibre/maplibre-native/releases/download/"
    f"ios-v{VERSION}/MapLibre.dynamic.xcframework.zip"
)
ROOT = Path(__file__).resolve().parent.parent


def main() -> None:
    lock_file = ROOT / "Veloq.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved"
    pins = json.loads(lock_file.read_text(encoding="utf-8"))["pins"]
    if len(pins) != 1:
        raise ValueError("Unexpected iOS package dependencies.")
    pin = pins[0]
    if (
        pin["identity"] != IDENTITY
        or pin["location"].removesuffix(".git") != LOCATION
        or pin["state"] != {"revision": REVISION, "version": VERSION}
    ):
        raise ValueError("MapLibre iOS package pin changed.")
    if len(sys.argv) == 2:
        manifest = Path(sys.argv[1]) / "checkouts" / IDENTITY / "Package.swift"
        package = manifest.read_text(encoding="utf-8")
        if XCFRAMEWORK_URL not in package or CHECKSUM not in package:
            raise ValueError("MapLibre package binary URL or checksum changed.")
    print(f"MapLibre iOS dependency locked to {VERSION} ({REVISION[:12]}).")


if __name__ == "__main__":
    main()
