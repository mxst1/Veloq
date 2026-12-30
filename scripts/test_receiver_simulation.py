import importlib.util
import pathlib
import subprocess
import tempfile
import unittest

spec = importlib.util.spec_from_file_location("receiver_simulation", pathlib.Path(__file__).with_name("receiver-simulation.py"))
fixture = importlib.util.module_from_spec(spec)
spec.loader.exec_module(fixture)


class Process:
    """A short stand-in for xcodebuild; each wait advances the test's phase."""
    def __init__(self, advance, after=4, result=0):
        self.step = 0
        self.returncode = None
        self.advance = advance
        self.after = after
        self.result = result

    def poll(self):
        return self.returncode

    def wait(self, timeout=None):
        self.step += 1
        self.advance(self.step)
        if self.step < self.after:
            raise subprocess.TimeoutExpired("xcodebuild", timeout)
        self.returncode = self.result
        return self.returncode


class ReceiverFixtureTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.container = pathlib.Path(self.directory.name)
        (self.container / "tmp").mkdir()
        self.marker = self.container / "tmp" / fixture.FLAG
        self.commands = []

    def run_command(self, command, **_):
        self.commands.append(command)
        if command[2] == "get_app_container":
            return subprocess.CompletedProcess(command, 0, str(self.container), "")
        return subprocess.CompletedProcess(command, 0, "", "")

    def route_commands(self):
        return [c[4] for c in self.commands if c[2] == "location"]

    def test_starts_only_after_native_ready_then_clears(self):
        def advance(step):
            if step == 1:
                self.assertEqual(self.route_commands(), [])
                self.marker.touch()
            elif step == 2:
                self.assertEqual(self.route_commands(), ["start"])
                self.marker.unlink()
        result = fixture.supervise("disposable", Process(advance), run=self.run_command, log=lambda _: None)
        self.assertEqual(result, 0)
        self.assertEqual(self.route_commands(), ["start", "clear"])
        self.assertTrue(all(c[3] == "disposable" for c in self.commands))

    def test_route_is_cleared_even_when_test_aborts_with_marker(self):
        def advance(step):
            if step == 1:
                self.marker.touch()
        result = fixture.supervise("disposable", Process(advance, result=65),
                                   run=self.run_command, log=lambda _: None)
        self.assertEqual(result, 65)
        self.assertEqual(self.route_commands(), ["start", "clear"])

    def test_missing_readiness_fails_even_if_xcodebuild_passed(self):
        result = fixture.supervise("disposable", Process(lambda _: None),
                                   run=self.run_command, log=lambda _: None)
        self.assertNotEqual(result, 0)
        self.assertEqual(self.route_commands(), [])

    def test_failed_start_is_not_counted_as_a_location_test(self):
        self.marker.touch()
        def command(args, **kwargs):
            result = self.run_command(args, **kwargs)
            if args[2:5] == ["location", "disposable", "start"]:
                return subprocess.CompletedProcess(args, 1, "", "route failed")
            return result
        result = fixture.supervise("disposable", Process(lambda _: None),
                                   run=command, log=lambda _: None)
        self.assertNotEqual(result, 0)
        self.assertEqual(self.route_commands(), ["start", "clear"])


if __name__ == "__main__":
    unittest.main()
