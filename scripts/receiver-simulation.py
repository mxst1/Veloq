"""Supervise XCTest and supply CoreSimulator locations once its receiver is ready.

The caller owns a new, disposable simulator. The readiness marker lives in the
UI test runner's container, not Veloq's data store. No app metrics are injected.
"""
import pathlib
import subprocess
import sys
import time

RUNNER = "app.veloq.logbook.uitests.xctrunner"
FLAG = "veloq-receiver-ready"


def supervise(device, process, *, run=subprocess.run, clock=time.monotonic,
              max_seconds=25 * 60, log=print):
    """Return xcodebuild's result, failing if the required route never starts."""
    prefix = ["xcrun", "simctl"]
    marker = None
    deadline = clock() + max_seconds
    started = False
    attempted = False
    active = False
    fixture_failed = False
    timed_out = False

    def call(*args):
        try:
            return run(prefix + list(args), capture_output=True, text=True, timeout=15)
        except (OSError, subprocess.TimeoutExpired) as error:
            log(f"Receiver fixture command failed: {error}")
            return None

    def clear():
        nonlocal active, fixture_failed
        result = call("location", device, "clear")
        if result is None or result.returncode != 0:
            log("Receiver fixture: simulator location cleanup failed.")
            fixture_failed = True
        else:
            active = False
            log("Receiver fixture: cleared the disposable simulator's location route.")

    try:
        while process.poll() is None:
            if clock() >= deadline:
                log("Receiver fixture: xcodebuild exceeded its 25-minute limit.")
                timed_out = True
                process.terminate()
                try:
                    process.wait(timeout=10)
                except subprocess.TimeoutExpired:
                    process.kill()
                    process.wait()
                break

            if marker is None:
                result = call("get_app_container", device, RUNNER, "data")
                if result is not None and result.returncode == 0:
                    container = pathlib.Path(result.stdout.strip())
                    if container.is_absolute():
                        marker = container / "tmp" / FLAG
                        log("Receiver fixture: located the XCTest runner's data container.")

            if marker is not None:
                if marker.is_file() and not attempted:
                    attempted = True
                    log("Receiver fixture: recording is active; starting 20 m/s CoreSimulator route.")
                    result = call("location", device, "start", "--speed=20", "--interval=1",
                                  "37.3317,-122.0307", "37.3317,-121.6500")
                    if result is None or result.returncode != 0:
                        log("Receiver fixture: route start failed: " + (result.stderr.strip() if result else "no result"))
                        fixture_failed = True
                    else:
                        started = active = True
                        log("Receiver fixture: operating-system route started.")
                elif active and not marker.is_file():
                    clear()
            try:
                process.wait(timeout=1)
            except subprocess.TimeoutExpired:
                pass
    finally:
        # Test assertion failures or a hung native suite must not leave a route
        # running. Also clear if a start command timed out after taking effect.
        if active or (attempted and not started):
            clear()

    if not started:
        log("Receiver fixture: no route was started. Check simulator identity, permission, and recorder readiness.")
    result = process.returncode
    if result is None or timed_out or fixture_failed or not started:
        return result or 1
    return result


def main():
    if len(sys.argv) < 4 or sys.argv[2] != "--":
        sys.exit("Usage: receiver-simulation.py <disposable-device-udid> -- <xcodebuild command>")
    proc = subprocess.Popen(sys.argv[3:])
    try:
        return supervise(sys.argv[1], proc, log=lambda message: print(message, flush=True))
    finally:
        if proc.poll() is None:
            proc.terminate()
            try:
                proc.wait(timeout=10)
            except subprocess.TimeoutExpired:
                proc.kill()
                proc.wait()


if __name__ == "__main__":
    sys.exit(main())
