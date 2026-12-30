"""Choose an installed iPhone by size from simctl's available-device JSON."""
import json
import sys

devices = json.load(sys.stdin)["devices"]
sdk_major = sys.argv[2].split(".")[0]
phones = [
    device
    for runtime, group in sorted(devices.items(), key=lambda item: ("iOS-" + sdk_major + "-" in item[0], item[0]), reverse=True)
    if "SimRuntime.iOS-" in runtime
    if int(runtime.split("iOS-")[-1].split("-")[0]) <= int(sdk_major)
    for device in group
    if device["name"].startswith("iPhone")
]
if not phones:
    sys.exit("Install an iPhone simulator runtime in Xcode.")
if sys.argv[1] == "large":
    preferred = [device for device in phones if "Max" in device["name"]]
else:
    preferred = [
        device for fragment in ["SE", "mini", "16e", "17e"]
        for device in phones if fragment in device["name"]
    ] or [device for device in phones if "Max" not in device["name"]]
device = (preferred or phones)[0]
print("Testing on " + device["name"], file=sys.stderr)
print(device["udid"])

