from contextlib import closing
import importlib.util
import json
import pathlib
import sqlite3
import tempfile
import unittest

spec = importlib.util.spec_from_file_location("receiver_simulation", pathlib.Path(__file__).with_name("receiver-simulation.py"))
fixture = importlib.util.module_from_spec(spec)
spec.loader.exec_module(fixture)

LIVE = {"speedKPH": 72, "freshAgeSeconds": 1, "acceptedSamples": 4, "distanceMeters": 60}


class NativeReceiverVerificationTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.path = pathlib.Path(self.directory.name) / "drives.sqlite"
        self.points = [
            {"time": 1001 + i, "accuracy": 4, "latitude": 37.3317,
             "longitude": -122.0307 + i * 0.000226, "distance": 0 if i == 0 else 20,
             "speed": 20}
            for i in range(4)
        ]

    def write_db(self, *, active=0, state="finished", points=None, distance=60):
        if points is None:
            points = self.points
        with closing(sqlite3.connect(self.path)) as db:
            db.execute("CREATE TABLE drives(id TEXT PRIMARY KEY, active INTEGER, payload BLOB)")
            db.execute("CREATE TABLE points(seq INTEGER PRIMARY KEY, drive TEXT, payload BLOB)")
            db.execute("INSERT INTO drives VALUES(?,?,?)", ("drive", active,
                       json.dumps({"state": state, "started": 1000, "ended": 1010, "distance": distance})))
            db.executemany("INSERT INTO points(drive,payload) VALUES(?,?)",
                           [("drive", json.dumps(p)) for p in points])
            db.commit()

    def test_live_and_finished_native_logbook(self):
        self.write_db()
        fixture.verify_live(LIVE)
        result = fixture.verify_database(self.path, LIVE)
        self.assertEqual(result["savedSamples"], 4)
        self.assertEqual(result["savedDistanceMeters"], 60)

    def test_stopped_stale_or_missing_live_data_fails(self):
        for fields in ({"speedKPH": 0}, {"freshAgeSeconds": 9}, {"acceptedSamples": 1}, {"distanceMeters": 0}):
            with self.subTest(fields=fields), self.assertRaises(RuntimeError):
                fixture.verify_live(dict(LIVE, **fields))

    def test_unfinished_record_is_not_success(self):
        self.write_db(active=1, state="recording")
        with self.assertRaisesRegex(RuntimeError, "finish path"):
            fixture.verify_database(self.path, LIVE)

    def test_missing_samples_fail(self):
        self.write_db(points=self.points[:1])
        with self.assertRaisesRegex(RuntimeError, "not saved"):
            fixture.verify_database(self.path, LIVE)

    def test_stationary_positions_fail_even_with_reported_speed(self):
        self.write_db(points=[dict(p, longitude=-122.0307) for p in self.points])
        with self.assertRaisesRegex(RuntimeError, "did not move"):
            fixture.verify_database(self.path, LIVE)

    def test_out_of_route_fix_fails(self):
        self.write_db(points=[dict(p, latitude=0) for p in self.points])
        with self.assertRaisesRegex(RuntimeError, "out-of-route"):
            fixture.verify_database(self.path, LIVE)

    def test_pre_start_location_is_never_counted(self):
        self.points[0]["time"] = 999
        self.write_db()
        with self.assertRaisesRegex(RuntimeError, "Stale or out-of-route"):
            fixture.verify_database(self.path, LIVE)

    def test_probe_success_is_diagnostic_not_a_native_pass(self):
        stats = {"api": "test fixture", "updateEvents": 5, "freshAccurateDistinctLocations": 5,
                 "measuredTravelMeters": 100, "movingSamplesNear20MPS": 4,
                 "errors": [], "diagnosticFlags": []}
        summary = fixture.probe_summary({"diagnosticOnly": True, "legacy": stats, "modern": stats, "passed": True})
        self.assertNotIn("passed", summary)
        self.assertEqual(summary["modern"]["movingSamplesNear20MPS"], 4)
        with self.assertRaisesRegex(RuntimeError, "Invalid independent probe"):
            fixture.probe_summary({"legacy": stats, "modern": stats})


if __name__ == "__main__":
    unittest.main()

