"""Required native Core Location check outside XCTest on a disposable simulator.

CoreSimulator alone generates the location fixes. The Debug-only simulator
entry point uses the ordinary Recorder's start, filter, and finish methods.
This host independently inspects the finished SQLite logbook read-only.
"""
from contextlib import closing
import json
import math
import os
import pathlib
import sqlite3
import subprocess
import sys
import time
import uuid

BUNDLE = "app.veloq.logbook"
START = "37.3317,-122.0307"
END = "37.3317,-121.6500"


def require(condition, detail):
    if not condition:
        raise RuntimeError(detail)


def verify_live(receipt):
    require(70 <= receipt["speedKPH"] <= 74, "Live speed was outside 70–74 km/h.")
    require(0 <= receipt["freshAgeSeconds"] <= 3, "No fresh live location sample.")
    require(receipt["acceptedSamples"] >= 4 and receipt["distanceMeters"] >= 30,
            "Not enough accepted live moving samples/distance.")


def verify_database(path, live):
    require(path.is_file(), "Native receiver did not create a logbook.")
    with closing(sqlite3.connect(path.resolve().as_uri() + "?mode=ro", uri=True)) as db:
        rows = db.execute("SELECT id,active,payload FROM drives").fetchall()
        require(len(rows) == 1, "Expected exactly one isolated drive.")
        drive_id, active, payload = rows[0]
        drive = json.loads(payload)
        require(active == 0 and drive["state"] == "finished" and drive.get("ended") is not None,
                "Native drive was not saved through the finish path.")
        all_rows = db.execute("SELECT drive,payload FROM points ORDER BY seq").fetchall()
        require(all(row[0] == drive_id for row in all_rows), "Unexpected unrelated route points.")
        points = [json.loads(row[1]) for row in all_rows]
    require(len(points) >= live["acceptedSamples"] >= 4, "Accepted live samples were not saved.")
    require(drive["distance"] >= live["distanceMeters"] >= 30, "Recorded distance was not persisted.")
    require(abs(sum(p["distance"] for p in points) - drive["distance"]) < 0.01,
            "Stored route and summary distance disagree.")
    require(all(p["time"] >= drive["started"] and 0 <= p["accuracy"] <= 35
                and math.isfinite(p["latitude"]) and abs(p["latitude"] - 37.3317) < 0.005
                and math.isfinite(p["longitude"]) and -122.035 < p["longitude"] < -121.64
                for p in points), "Stale or out-of-route points in the native logbook.")
    require(all(a["time"] < b["time"] for a, b in zip(points, points[1:])),
            "Native route timestamps are not strictly increasing.")
    moving = [p for p in points if p.get("speed") is not None and 70 <= p["speed"] * 3.6 <= 74]
    require(len(moving) >= 2, "Expected at least two accepted 20 m/s receiver-route samples.")
    require(len({(p["latitude"], p["longitude"]) for p in moving}) >= 2,
            "Saved native route did not move.")
    return {"savedSamples": len(points), "savedDistanceMeters": drive["distance"],
            "movingSamplesNear20MPS": len(moving), "savedState": drive["state"]}


def wait_for(path, timeout):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if path.is_file():
            return
        time.sleep(0.5)
    raise RuntimeError(f"Timed out waiting for {path.name} ({timeout}s).")


def probe_summary(report):
    require(report.get("diagnosticOnly") is True, "Invalid independent probe receipt.")
    return {mode: {field: report[mode][field] for field in (
        "api", "updateEvents", "freshAccurateDistinctLocations", "measuredTravelMeters",
        "movingSamplesNear20MPS", "errors", "diagnosticFlags")}
            for mode in ("legacy", "modern")}


def independent_probe(call, device, output):
    """A fresh, foreground process without Recorder sensors or MapKit.

    This is diagnostic evidence ONLY; it may never satisfy the primary gate.
    """
    call("terminate", device, BUNDLE, required=False)
    call("location", device, "clear")
    call("location", device, "set", START)
    time.sleep(1)
    call("location", device, "start", "--speed=20", "--interval=1", START, END)
    time.sleep(2)
    container = pathlib.Path(call("get_app_container", device, BUNDLE, "data").stdout.strip())
    require(container.is_absolute(), "Could not resolve the disposable probe's data container.")
    token = str(uuid.uuid4()).upper()
    folder = container / "tmp" / ("test." + token)
    environment = dict(os.environ, SIMCTL_CHILD_VELOQ_TEST_ID=token)
    call("launch", device, BUNDLE, "-ui-isolated", "-qa-location-probe", env=environment)
    print("Independent receiver diagnostics: foreground legacy and modern location APIs, no map or background session.", flush=True)
    receipt = folder / "native-probe.json"
    wait_for(receipt, 45)
    report = json.loads(receipt.read_text())
    summary = probe_summary(report)
    (output / "native-receiver-probe.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print("Independent receiver probe (diagnostic ONLY): " + json.dumps(summary), flush=True)
    return summary


def check(device, app, output):
    def call(*args, required=True, env=None, timeout=30):
        result = subprocess.run(["xcrun", "simctl", *args], capture_output=True, text=True,
                                env=env, timeout=timeout)
        if required and result.returncode != 0:
            raise RuntimeError(f"simctl {args[0]} failed: {result.stderr.strip()}")
        return result

    result = {"passed": False, "source": "CoreSimulator outside XCTest"}
    folder = None
    live = None
    output.mkdir(parents=True, exist_ok=True)
    (output / "screens").mkdir(exist_ok=True)
    try:
        require(app.is_dir(), "The native check requires the Debug iOS Simulator app.")
        call("terminate", device, BUNDLE, required=False)
        call("install", device, str(app.resolve()), timeout=60)
        call("privacy", device, "grant", "location", BUNDLE)
        call("location", device, "clear")
        container = pathlib.Path(call("get_app_container", device, BUNDLE, "data").stdout.strip())
        require(container.is_absolute(), "Could not resolve the disposable app's container.")
        token = str(uuid.uuid4()).upper()
        folder = container / "tmp" / ("test." + token)
        require(not folder.exists(), "Unexpected pre-existing QA logbook.")
        # Standalone (not under XCTest) lets us establish the operating-system
        # location provider before Veloq subscribes. Keep the route moving so
        # it produces fresh coordinates after recording starts. The actual
        # Recorder and the read-only DB check reject pre-start fixes.
        call("location", device, "set", START)
        time.sleep(1)
        call("location", device, "start", "--speed=20", "--interval=1", START, END)
        print("Native receiver: simulator started the 20 m/s route before app launch.", flush=True)
        time.sleep(2)
        environment = dict(os.environ, SIMCTL_CHILD_VELOQ_TEST_ID=token)
        call("launch", device, BUNDLE, "-ui-isolated", "-ui-receiver-log", "-qa-native-receiver", env=environment)
        wait_for(folder / "native-ready", 40)
        print("Native receiver: authorized Recorder started outside XCTest.", flush=True)
        wait_for(folder / "native-live.json", 65)
        live = json.loads((folder / "native-live.json").read_text())
        verify_live(live)
        print("Native receiver: fresh live speed and moving samples verified.", flush=True)
        call("io", device, "screenshot", str((output / "screens" / "native-receiver-live.png").resolve()))
        (folder / "native-finish").touch()
        wait_for(folder / "native-saved", 20)
        call("terminate", device, BUNDLE)
        result.update(live)
        result.update(verify_database(folder / "drives.sqlite", live))
        result["passed"] = True
        print("Native receiver: persisted route verified independently. " + json.dumps(result), flush=True)
    except (OSError, ValueError, KeyError, RuntimeError, sqlite3.Error, subprocess.TimeoutExpired) as error:
        result["error"] = str(error)
        print("Native receiver failed: " + str(error), file=sys.stderr, flush=True)
        # Only troubleshoot an already-started primary recorder with no fresh
        # live receipt. The primary result remains failed even if a probe sees
        # locations; it does not exercise the normal Recorder/SQLite path.
        if folder is not None and (folder / "native-ready").is_file() and not (folder / "native-live.json").is_file():
            try:
                result["independentProbe"] = independent_probe(call, device, output)
            except (OSError, ValueError, KeyError, RuntimeError, subprocess.TimeoutExpired) as probe_error:
                result["independentProbeError"] = str(probe_error)
                print("Independent receiver probe failed: " + str(probe_error), file=sys.stderr, flush=True)
        # Keep system diagnostics bounded; the simulator and app data are disposable.
        try:
            diagnostic = call("spawn", device, "log", "show", "--style", "compact", "--last", "5m",
                              "--predicate", 'process == "locationd" OR (subsystem == "app.veloq.logbook" AND category == "Receiver QA")',
                              required=False)
            (output / "native-receiver.log").write_text(diagnostic.stdout + "\n" + diagnostic.stderr, encoding="utf-8")
            print("\n".join(diagnostic.stdout.splitlines()[-100:]), flush=True)
        except (OSError, subprocess.TimeoutExpired):
            print("Native receiver: system log retrieval unavailable.", file=sys.stderr, flush=True)
    finally:
        try:
            call("terminate", device, BUNDLE, required=False)
            call("location", device, "clear")
        except (OSError, RuntimeError, subprocess.TimeoutExpired) as error:
            result["passed"] = False
            result["cleanupError"] = str(error)
        (output / "native-receiver.json").write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")
    return 0 if result["passed"] else 1


if __name__ == "__main__":
    if len(sys.argv) != 4:
        sys.exit("Usage: receiver-simulation.py <disposable UDID> <Debug simulator .app> <output directory>")
    sys.exit(check(sys.argv[1], pathlib.Path(sys.argv[2]), pathlib.Path(sys.argv[3])))

