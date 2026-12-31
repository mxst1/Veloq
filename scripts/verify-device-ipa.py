"""Check the ordinary, unsigned iPhone build, including the embedded MapLibre dylib."""
import hashlib
import json
from pathlib import Path
import plistlib
import struct
import subprocess
import sys
import zipfile

MAPLIBRE_VERSION = "7.2.0"
MAPLIBRE_LICENSE_SHA256 = "554cff8b6f6d2e77629e8c6eab769844ab86adc610ca2d60401ba2e0dce3c229"
IOS17 = 17 << 16
IOS15_5 = (15 << 16) | (5 << 8)


def inspect_macho(binary: bytes, expected_kind: int) -> dict:
    """A thin 64-bit ARM iPhone binary; LC_BUILD_VERSION distinguishes device/simulator."""
    magic, cpu, _, kind, commands, command_bytes, _, _ = struct.unpack_from("<8I", binary)
    assert (magic, cpu, kind) == (0xFEEDFACF, 0x0100000C, expected_kind), "Wrong Mach-O architecture/type"
    assert len(binary) >= 32 + command_bytes
    offset = 32
    platforms = []
    loads = []
    rpaths = []
    identity = []
    for _ in range(commands):
        cmd, size = struct.unpack_from("<II", binary, offset)
        assert size >= 8 and offset + size <= 32 + command_bytes
        if cmd == 0x32:  # LC_BUILD_VERSION: platform 2 is iOS; 7 is simulator.
            assert size >= 24
            platforms.append(struct.unpack_from("<II", binary, offset + 8))
        elif cmd in (0xC, 0xD, 0x80000018, 0x8000001F, 0x8000001C):
            assert size >= 12
            start = struct.unpack_from("<I", binary, offset + 8)[0]
            assert 0 < start < size
            value = binary[offset + start : offset + size].split(b"\0", 1)[0].decode("utf-8")
            if cmd == 0x8000001C:  # LC_RPATH
                rpaths.append(value)
            elif cmd == 0xD:  # LC_ID_DYLIB
                identity.append(value)
            else:
                loads.append(value)
        offset += size
    assert offset == 32 + command_bytes
    assert len(platforms) == 1 and platforms[0][0] == 2, "Wrong Mach-O platform"
    return {"minimum": platforms[0][1], "loads": loads, "rpaths": rpaths, "identity": identity}


def ensure_no_entitlements(bundle: Path) -> None:
    # Unsigned linkage may carry an ad-hoc Mach-O signature. Neither the app
    # nor its embedded mapping framework may carry user/CarPlay entitlements.
    result = subprocess.run(
        ["/usr/bin/codesign", "-d", "--entitlements", ":-", str(bundle)],
        capture_output=True,
    )
    if result.stdout.strip():
        assert not plistlib.loads(result.stdout), f"Unexpected entitlements: {bundle.name}"


def verify(app: Path, ipa: Path, revision: str) -> dict:
    info = plistlib.loads((app / "Info.plist").read_bytes())
    assert info["CFBundleIdentifier"] == "app.veloq.logbook"
    assert info["CFBundlePackageType"] == "APPL"
    assert info["CFBundleSupportedPlatforms"] == ["iPhoneOS"]
    assert info["DTPlatformName"] == "iphoneos"
    assert info["MinimumOSVersion"] == "17.0"
    assert info["UIDeviceFamily"] == [1]
    # A compiled icon is required; the source artwork is supplied by the user.
    primary_icon = info.get("CFBundleIcons", {}).get("CFBundlePrimaryIcon", {})
    assert primary_icon.get("CFBundleIconName") == "AppIcon", "AppIcon not registered"
    assert "AppIcon60x60" in primary_icon.get("CFBundleIconFiles", []), "AppIcon iPhone entry missing"
    icon = app / "AppIcon60x60@2x.png"
    assert icon.is_file() and icon.read_bytes().startswith(b"\x89PNG\r\n\x1a\n"), "Compiled iPhone icon missing"
    assert (app / "Assets.car").is_file(), "Compiled asset catalog missing"
    # Xcode emits this directory when it extracts the app intents metadata.
    # Its presence does not prove that Siri registers a free-sideload install.
    intent_dirs = [item for item in app.iterdir() if item.is_dir() and item.name.lower() == "metadata.appintents"]
    assert len(intent_dirs) == 1, "App Intents metadata directory missing"
    intent_files = [item for item in intent_dirs[0].rglob("*") if item.is_file()]
    assert any(item.stat().st_size > 0 for item in intent_files), "App Intents metadata missing"
    assert not info.get("NSAppTransportSecurity", {}).get("NSExceptionDomains")
    assert not info.get("NSAppTransportSecurity", {}).get("NSAllowsArbitraryLoads")
    assert "CPTemplateApplicationSceneSessionRoleApplication" not in str(info)
    assert info.get("NSSupportsLiveActivities") is True, "Host does not enable Live Activities"
    assert not info.get("NSSupportsLiveActivitiesFrequentUpdates"), "Unnecessary frequent update flag"
    assert not (app / "embedded.mobileprovision").exists()
    assert not (app / "_CodeSignature" / "CodeResources").exists()
    assert not list(app.glob("*.debug.dylib"))
    ensure_no_entitlements(app)

    executable = info["CFBundleExecutable"]
    binary = (app / executable).read_bytes()
    app_mach = inspect_macho(binary, 2)
    assert app_mach["minimum"] == IOS17
    for sentinel in (b"native-live.json", b"-qa-native-receiver", b"NativeLocationProbeView", b"CarPlayLogbookScene"):
        assert sentinel not in binary, f"Debug or optional CarPlay code present: {sentinel!r}"

    # The shared WidgetKit extension includes launchers and a locally updated
    # Live Activity; ordinary extension signing, no CarPlay/App Group entitlement.
    extension = app / "PlugIns/VeloqDriveActivity.appex"
    assert extension.is_dir(), "Drive Activity extension not embedded"
    assert list((app / "PlugIns").glob("*.appex")) == [extension], "Unexpected extensions"
    extension_info = plistlib.loads((extension / "Info.plist").read_bytes())
    assert extension_info["CFBundleIdentifier"] == "app.veloq.logbook.DriveActivity"
    assert extension_info["CFBundlePackageType"] == "XPC!"
    assert extension_info["NSExtension"]["NSExtensionPointIdentifier"] == "com.apple.widgetkit-extension"
    assert extension_info["CFBundleSupportedPlatforms"] == ["iPhoneOS"]
    assert extension_info["DTPlatformName"] == "iphoneos"
    assert extension_info["MinimumOSVersion"] == info["MinimumOSVersion"]
    assert extension_info["UIDeviceFamily"] == [1]
    assert extension_info["CFBundleShortVersionString"] == info["CFBundleShortVersionString"]
    assert extension_info["CFBundleVersion"] == info["CFBundleVersion"]
    assert not (extension / "embedded.mobileprovision").exists()
    assert not (extension / "_CodeSignature" / "CodeResources").exists()
    assert not list(extension.glob("*.debug.dylib"))
    ensure_no_entitlements(extension)
    extension_executable = extension_info["CFBundleExecutable"]
    assert extension_executable == "VeloqDriveActivity"
    extension_binary = (extension / extension_executable).read_bytes()
    extension_mach = inspect_macho(extension_binary, 2)
    assert extension_mach["minimum"] == IOS17
    assert not any("MapLibre" in load for load in extension_mach["loads"]), "Widget must not load the map SDK"
    assert b"-qa-native-receiver" not in extension_binary

    # The library was distributed as a DYNAMIC XCFramework. A link-only or a
    # simulator-only package builds but cannot launch after signing on iPhone.
    framework = app / "Frameworks/MapLibre.framework"
    assert framework.is_dir(), "MapLibre.framework not embedded"
    framework_info = plistlib.loads((framework / "Info.plist").read_bytes())
    assert framework_info["CFBundlePackageType"] == "FMWK"
    assert framework_info["CFBundleIdentifier"] == "com.maplibre.mapbox"
    assert framework_info["CFBundleShortVersionString"] == MAPLIBRE_VERSION
    assert framework_info["CFBundleSupportedPlatforms"] == ["iPhoneOS"]
    assert framework_info["DTPlatformName"] == "iphoneos"
    assert framework_info["MinimumOSVersion"] == "15.5"
    assert framework_info["CFBundleExecutable"] == "MapLibre"
    framework_binary = (framework / "MapLibre").read_bytes()
    framework_mach = inspect_macho(framework_binary, 6)
    assert framework_mach["minimum"] == IOS15_5 < app_mach["minimum"]
    install_name = "@rpath/MapLibre.framework/MapLibre"
    assert framework_mach["identity"] == [install_name]
    assert install_name in app_mach["loads"], "Veloq is not linked to embedded MapLibre"
    assert "@executable_path/Frameworks" in app_mach["rpaths"], "Missing framework runpath"
    ensure_no_entitlements(framework)
    assert not (framework / "embedded.mobileprovision").exists()
    privacy = plistlib.loads((framework / "PrivacyInfo.xcprivacy").read_bytes())
    assert privacy["NSPrivacyTracking"] is False
    licenses = list(app.rglob("MapLibre-LICENSE.txt"))
    assert len(licenses) == 1
    normalized = licenses[0].read_text(encoding="utf-8").encode("utf-8")
    assert hashlib.sha256(normalized).hexdigest() == MAPLIBRE_LICENSE_SHA256

    root = "Payload/Veloq.app/"
    framework_root = root + "Frameworks/MapLibre.framework/"
    extension_root = root + "PlugIns/VeloqDriveActivity.appex/"
    license_entry = root + licenses[0].relative_to(app).as_posix()
    with zipfile.ZipFile(ipa) as archive:
        names = archive.namelist()
        assert all(name == "Payload/" or name.startswith(root) for name in names)
        assert root + "Info.plist" in names and root + executable in names
        assert archive.read(root + executable) == binary
        assert archive.read(root + icon.name) == icon.read_bytes()
        assert archive.read(root + "Assets.car") == (app / "Assets.car").read_bytes()
        for member in intent_files:
            assert archive.read(root + member.relative_to(app).as_posix()) == member.read_bytes()
        assert archive.read(framework_root + "MapLibre") == framework_binary
        assert archive.read(extension_root + "Info.plist") == (extension / "Info.plist").read_bytes()
        assert archive.read(extension_root + extension_executable) == extension_binary
        assert archive.read(license_entry) == licenses[0].read_bytes()
        assert framework_root + "PrivacyInfo.xcprivacy" in names
        for member in (root + executable, framework_root + "MapLibre", extension_root + extension_executable):
            assert archive.getinfo(member).external_attr >> 16 & 0o111
        assert archive.testzip() is None
    digest = hashlib.sha256(ipa.read_bytes()).hexdigest()
    return {
        "revision": revision,
        "configuration": "Release",
        "bundleIdentifier": info["CFBundleIdentifier"],
        "version": info["CFBundleShortVersionString"],
        "build": info["CFBundleVersion"],
        "minimumIOS": info["MinimumOSVersion"],
        "architecture": "arm64",
        "platform": "iPhoneOS (device)",
        "provisionedAndSigned": False,
        "requiresSigningBeforeInstallation": True,
        "carPlay": False,  # No entitled CarPlay template application.
        "carPlayLiveActivities": True,  # iOS 26 presentation; hardware not tested here.
        "widgetExtensionEmbedded": True,
        "appIntentsMetadataEmbedded": True,  # Siri invocation not tested here.
        "appIconSHA256": hashlib.sha256(icon.read_bytes()).hexdigest(),
        "widgetBundleIdentifier": extension_info["CFBundleIdentifier"],
        "widgetArchitecture": "arm64",
        "widgetRequiresSigningBeforeInstallation": True,
        "widgetSHA256": hashlib.sha256(extension_binary).hexdigest(),
        "mapLibreVersion": MAPLIBRE_VERSION,
        "mapLibreFrameworkEmbedded": True,
        "mapLibreFrameworkSHA256": hashlib.sha256(framework_binary).hexdigest(),
        "mapLibreNoticeBundled": True,
        "sha256": digest,
        "bytes": ipa.stat().st_size,
    }


if __name__ == "__main__":
    app, ipa = map(Path, sys.argv[1:3])
    manifest = verify(app, ipa, sys.argv[3])
    (ipa.parent / "build-info.json").write_text(json.dumps(manifest, indent=2) + "\n")
    (ipa.parent / (ipa.name + ".sha256")).write_text(manifest["sha256"] + "  " + ipa.name + "\n")
    print(json.dumps(manifest, indent=2))
