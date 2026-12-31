"""Exercise packaging verification without Xcode or a distributable test binary."""
import importlib.util
from pathlib import Path
import plistlib
import struct
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch
import zipfile

spec = importlib.util.spec_from_file_location("verify_ipa", Path(__file__).with_name("verify-device-ipa.py"))
verifier = importlib.util.module_from_spec(spec)
spec.loader.exec_module(verifier)
INSTALL_NAME = "@rpath/MapLibre.framework/MapLibre"


def string_command(cmd, text, header_size):
    value = text.encode("utf-8") + b"\0"
    size = (header_size + len(value) + 7) & ~7
    return struct.pack("<III", cmd, size, header_size) + bytes(header_size - 12) + value.ljust(size - header_size, b"\0")


def binary(kind=2, platform=2, minimum=17 << 16, linked=True):
    commands = [struct.pack("<6I", 0x32, 24, platform, minimum, 26 << 16, 0)]
    if kind == 6:
        commands.append(string_command(0xD, INSTALL_NAME, 24))
    elif linked:
        commands.append(string_command(0xC, INSTALL_NAME, 24))
        commands.append(string_command(0x8000001C, "@executable_path/Frameworks", 12))
    return struct.pack("<8I", 0xFEEDFACF, 0x0100000C, 0, kind, len(commands), sum(map(len, commands)), 0, 0) + b"".join(commands)


class DeviceIPA(unittest.TestCase):
    def setUp(self):
        self.tmp = TemporaryDirectory()
        self.root = Path(self.tmp.name)
        self.app = self.root / "Veloq.app"
        self.framework = self.app / "Frameworks/MapLibre.framework"
        self.framework.mkdir(parents=True)
        self.extension = self.app / "PlugIns/VeloqDriveActivity.appex"
        self.extension.mkdir(parents=True)
        self.ipa = self.root / "synthetic-not-installable.ipa"
        (self.app / "Info.plist").write_bytes(plistlib.dumps({
            "CFBundleIdentifier": "app.veloq.logbook", "CFBundlePackageType": "APPL",
            "CFBundleSupportedPlatforms": ["iPhoneOS"], "DTPlatformName": "iphoneos",
            "MinimumOSVersion": "17.0", "UIDeviceFamily": [1], "CFBundleExecutable": "Veloq",
            "CFBundleShortVersionString": "0.1.0", "CFBundleVersion": "1",
            "NSSupportsLiveActivities": True,
            "CFBundleIcons": {"CFBundlePrimaryIcon": {"CFBundleIconName": "AppIcon", "CFBundleIconFiles": ["AppIcon60x60"]}},
        }))
        (self.framework / "Info.plist").write_bytes(plistlib.dumps({
            "CFBundleIdentifier": "com.maplibre.mapbox", "CFBundlePackageType": "FMWK",
            "CFBundleSupportedPlatforms": ["iPhoneOS"], "DTPlatformName": "iphoneos",
            "MinimumOSVersion": "15.5", "CFBundleExecutable": "MapLibre",
            "CFBundleShortVersionString": verifier.MAPLIBRE_VERSION,
        }))
        (self.extension / "Info.plist").write_bytes(plistlib.dumps({
            "CFBundleIdentifier": "app.veloq.logbook.DriveActivity", "CFBundlePackageType": "XPC!",
            "CFBundleSupportedPlatforms": ["iPhoneOS"], "DTPlatformName": "iphoneos",
            "MinimumOSVersion": "17.0", "UIDeviceFamily": [1], "CFBundleExecutable": "VeloqDriveActivity",
            "CFBundleShortVersionString": "0.1.0", "CFBundleVersion": "1",
            "NSExtension": {"NSExtensionPointIdentifier": "com.apple.widgetkit-extension"},
        }))
        (self.extension / "VeloqDriveActivity").write_bytes(binary(linked=False))
        (self.app / "Veloq").write_bytes(binary())
        # This synthetic fixture verifies presence, not real PNG rendering.
        (self.app / "AppIcon60x60@2x.png").write_bytes(b"\x89PNG\r\n\x1a\nfixture")
        (self.app / "Assets.car").write_bytes(b"fixture catalog")
        metadata = self.app / "Metadata.appintents"
        metadata.mkdir()
        (metadata / "extract.actionsdata").write_bytes(b"fixture shortcut metadata")
        (self.framework / "MapLibre").write_bytes(binary(kind=6, minimum=verifier.IOS15_5))
        (self.framework / "PrivacyInfo.xcprivacy").write_bytes(plistlib.dumps({"NSPrivacyTracking": False}))
        license_path = Path(__file__).resolve().parent.parent / "Veloq/Resources/MapLibre-LICENSE.txt"
        (self.app / "MapLibre-LICENSE.txt").write_bytes(license_path.read_bytes())

    def tearDown(self):
        self.tmp.cleanup()

    def pack(self):
        with zipfile.ZipFile(self.ipa, "w") as archive:
            for path in self.app.rglob("*"):
                if not path.is_file():
                    continue
                info = zipfile.ZipInfo("Payload/Veloq.app/" + path.relative_to(self.app).as_posix())
                info.create_system = 3
                info.external_attr = (0o100755 << 16)
                archive.writestr(info, path.read_bytes())

    def verify(self):
        self.pack()
        # Real CI never skips entitlement inspection. This fixture is only
        # Mach-O header bytes on a non-Apple platform, not a signed product.
        with patch.object(verifier, "ensure_no_entitlements"):
            return verifier.verify(self.app, self.ipa, "test-fixture")

    def test_arm64_device_framework_embedded(self):
        result = self.verify()
        self.assertTrue(result["mapLibreFrameworkEmbedded"])
        self.assertEqual(result["mapLibreVersion"], verifier.MAPLIBRE_VERSION)
        self.assertTrue(result["requiresSigningBeforeInstallation"])
        self.assertTrue(result["carPlayLiveActivities"])
        self.assertFalse(result["carPlay"])
        self.assertTrue(result["widgetExtensionEmbedded"])
        self.assertTrue(result["appIntentsMetadataEmbedded"])
        self.assertEqual(len(result["appIconSHA256"]), 64)
        self.assertEqual(result["widgetBundleIdentifier"], "app.veloq.logbook.DriveActivity")

    def test_missing_compiled_icon_rejected(self):
        (self.app / "AppIcon60x60@2x.png").unlink()
        with self.assertRaisesRegex(AssertionError, "Compiled iPhone icon missing"):
            self.verify()

    def test_missing_intents_metadata_rejected(self):
        (self.app / "Metadata.appintents").rename(self.app / "Missing")
        with self.assertRaisesRegex(AssertionError, "App Intents metadata directory missing"):
            self.verify()

    def test_missing_widget_rejected(self):
        self.extension.rename(self.extension.with_name("Wrong.appex"))
        with self.assertRaisesRegex(AssertionError, "extension not embedded"):
            self.verify()

    def test_simulator_widget_rejected(self):
        (self.extension / "VeloqDriveActivity").write_bytes(binary(platform=7, linked=False))
        with self.assertRaisesRegex(AssertionError, "Wrong Mach-O platform"):
            self.verify()

    def test_widget_cannot_have_a_mobileprovision(self):
        (self.extension / "embedded.mobileprovision").write_bytes(b"fake")
        with self.assertRaises(AssertionError):
            self.verify()

    def test_widget_disabled_flag_rejected(self):
        path = self.app / "Info.plist"
        info = plistlib.loads(path.read_bytes())
        info["NSSupportsLiveActivities"] = False
        path.write_bytes(plistlib.dumps(info))
        with self.assertRaisesRegex(AssertionError, "does not enable Live Activities"):
            self.verify()

    def test_simulator_framework_rejected(self):
        (self.framework / "MapLibre").write_bytes(binary(kind=6, platform=7, minimum=verifier.IOS15_5))
        with self.assertRaisesRegex(AssertionError, "Wrong Mach-O platform"):
            self.verify()

    def test_not_linked_rejected(self):
        (self.app / "Veloq").write_bytes(binary(linked=False))
        with self.assertRaisesRegex(AssertionError, "not linked"):
            self.verify()

    def test_missing_embedded_framework_rejected(self):
        # Rename inside the fixture's private temporary directory only.
        self.framework.rename(self.framework.with_name("Wrong.framework"))
        with self.assertRaisesRegex(AssertionError, "not embedded"):
            self.verify()

    def test_debug_code_rejected(self):
        (self.app / "Veloq").write_bytes(binary() + b"-qa-native-receiver")
        with self.assertRaisesRegex(AssertionError, "Debug or optional"):
            self.verify()


if __name__ == "__main__":
    unittest.main()
