import importlib.util
import pathlib
import unittest

spec = importlib.util.spec_from_file_location("choose_simulator", pathlib.Path(__file__).with_name("choose-simulator.py"))
helper = importlib.util.module_from_spec(spec)
spec.loader.exec_module(helper)


def fixture(version, name, udid="phone", available=True):
    return {"com.apple.CoreSimulator.SimRuntime.iOS-" + version:
            [{"name": name, "udid": udid, "isAvailable": available,
              "deviceTypeIdentifier": "com.apple.CoreSimulator.SimDeviceType." + name.replace(" ", "-")}]}


class TestSimulatorSelector(unittest.TestCase):
    def test_minimum_major_skips_old_se(self):
        devices = fixture("16-4", "iPhone SE", "too-old") | fixture("18-3", "iPhone 16", "eligible")
        self.assertEqual(helper.choose(devices, "compact", "18.3")[1], "eligible")

    def test_no_newer_sdk_or_unavailable_runtime(self):
        devices = fixture("27-1", "iPhone SE", "too-new") | fixture("26-9", "iPhone SE", "offline", False)
        with self.assertRaisesRegex(ValueError, "Install an iPhone"):
            helper.choose(devices, "compact", "27.0")

    def test_dimensions_and_numeric_minor(self):
        phones = fixture("26-9", "iPhone 16e", "old") | fixture("26-10", "iPhone 17e", "compact")
        phones["com.apple.CoreSimulator.SimRuntime.iOS-26-10"].append({"name": "iPhone 17 Pro Max", "udid": "large"})
        self.assertEqual(helper.choose(phones, "compact", "26.10")[1], "compact")
        self.assertEqual(helper.choose(phones, "large", "26.10")[1], "large")

    def test_non_ios_ignored(self):
        with self.assertRaises(ValueError):
            helper.choose({"com.apple.CoreSimulator.SimRuntime.watchOS-26-0": []}, "large", "26.0")

    def test_disposable_configuration(self):
        devices = fixture("26-0", "iPhone 17 Pro Max") | fixture("25-0", "iPhone SE")
        self.assertEqual(helper.choose(devices, "large", "26.0", configuration=True),
                         ("com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro-Max",
                          "com.apple.CoreSimulator.SimRuntime.iOS-26-0"))
        self.assertEqual(helper.choose(devices, "compact", "26.0", configuration=True),
                         ("com.apple.CoreSimulator.SimDeviceType.iPhone-SE",
                          "com.apple.CoreSimulator.SimRuntime.iOS-25-0"))

    def test_missing_device_type_rejected_for_disposable(self):
        devices = fixture("26-0", "iPhone 17")
        del next(iter(devices.values()))[0]["deviceTypeIdentifier"]
        with self.assertRaises(ValueError):
            helper.choose(devices, "compact", "26.0", configuration=True)


if __name__ == "__main__":
    unittest.main()
