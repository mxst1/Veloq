"""Choose an available iPhone that can actually run the iOS 17 app."""
import json
import re
import sys


def choose(devices, size, sdk, configuration=False):
    if size not in ("compact", "large"):
        raise ValueError("Size must be compact or large.")
    major_minor = tuple(int(v) for v in sdk.split(".")[:2])
    sdk_minor = major_minor[1] if len(major_minor) == 2 else 99
    candidates = []
    for runtime, group in devices.items():
        match = re.search(r"\.SimRuntime\.iOS-(\d+)(?:-(\d+))?(?:-\d+)?$", runtime)
        if not match:
            continue
        version = (int(match[1]), int(match[2] or 0))
        if version < (17, 0) or version > (major_minor[0], sdk_minor):
            continue
        for device in group:
            name = device.get("name", "")
            if not name.startswith("iPhone") or not device.get("udid") or device.get("isAvailable") is False:
                continue
            device_type = device.get("deviceTypeIdentifier")
            if configuration and not device_type:
                continue
            if size == "large":
                shape = 3 if "Max" in name else (2 if "Plus" in name else 1)
            else:
                shape = 3 if re.search(r"\b(SE|mini|\d+e)\b", name, re.I) else (1 if "Max" in name or "Plus" in name else 2)
            candidates.append((shape, version, name, device["udid"], device_type or "", runtime))
    if not candidates:
        raise ValueError("Install an iPhone Simulator runtime for iOS 17 or later supported by this Xcode.")
    _, _, name, udid, device_type, runtime = max(candidates)
    if configuration:
        return device_type, runtime
    return name, udid


if __name__ == "__main__":
    try:
        config = len(sys.argv) == 4 and sys.argv[3] == "--configuration"
        if len(sys.argv) != 3 and not config:
            raise ValueError("Usage: choose-simulator.py compact|large SDK [--configuration]")
        first, second = choose(json.load(sys.stdin)["devices"], sys.argv[1], sys.argv[2], configuration=config)
    except (ValueError, IndexError, KeyError) as error:
        sys.exit(str(error))
    if config:
        print(first + " " + second)
    else:
        print("Testing on " + first, file=sys.stderr)
        print(second)
