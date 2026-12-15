import json
import os
from pathlib import Path
import plistlib
import subprocess
import sys
import tempfile
import unittest
import zipfile

CI = Path(__file__).resolve().parents[1] / "ci"
sys.path.insert(0, str(CI))
from configure_client import api_pair, configure, read_configuration


class ConfigurationTests(unittest.TestCase):
    pair = {"api_id": "234567", "api_hash": "a1" * 16}

    def setUp(self):
        work = tempfile.TemporaryDirectory()
        self.addCleanup(work.cleanup)
        self.root = Path(work.name)

    def template(self, device=True, extra=(), **override):
        root = "Payload/Telegram.app/" if device else "Telegram.app/"
        source = self.root / ("app.ipa" if device else "sim.zip")
        info = dict(CFBundleIdentifier="org.devgram.messenger", CFBundleExecutable="Telegram",
                    CFBundleSupportedPlatforms=["iPhoneOS" if device else "iPhoneSimulator"],
                    DevGramStandalone=True, DevGramLocalConfigurationVersion=1)
        info.update(override)
        with zipfile.ZipFile(source, "w") as archive:
            archive.writestr(root + "Info.plist", plistlib.dumps(info))
            executable = zipfile.ZipInfo(root + "Telegram")
            executable.external_attr = 0o100755 << 16
            archive.writestr(executable, b"executable")
            for name in extra:
                archive.writestr(root + name, b"existing")
        return source, root

    def test_only_app_pair_from_configuration(self):
        config = self.root / "private.json"
        config.write_text(json.dumps({**self.pair, "api_id": 234567, "extra": "ignored"}))
        self.assertEqual(read_configuration(config), self.pair)
        gradle = self.root / "gradle.properties"
        gradle.write_text("OTHER=ignored\nAPP_ID = 234567\nAPP_HASH=" + self.pair["api_hash"].upper())
        self.assertEqual(read_configuration(gradle), self.pair)
        gradle.write_text(gradle.read_text() + "\nAPP_ID=5\n")
        with self.assertRaises(ValueError):
            read_configuration(gradle)

    def test_invalid_inputs(self):
        for value in (True, None, 0, -1, 2**31, "01", " 12", "1.5", "12\n", "１２"):
            with self.subTest(value=value), self.assertRaises(ValueError):
                api_pair(value, self.pair["api_hash"])
        for value in (None, 42, "a" * 31, "x" * 32, "0" * 32, "b" * 33):
            with self.subTest(value=value), self.assertRaises(ValueError):
                api_pair(234567, value)
        with self.assertRaises(ValueError):
            read_configuration(CI / "simulator.json")

    def test_preserves_template_and_code(self):
        for device in (True, False):
            source, root = self.template(device)
            original = source.read_bytes()
            destination = self.root / ("configured" + source.suffix)
            configure(source, destination, self.pair)
            self.assertEqual(source.read_bytes(), original)
            self.assertEqual(destination.stat().st_mode & 0o777, 0o600)
            with zipfile.ZipFile(destination) as final, zipfile.ZipFile(source) as initial:
                resource = root + "DevGramAPI.plist"
                self.assertEqual(final.namelist(), initial.namelist() + [resource])
                self.assertEqual(plistlib.loads(final.read(resource)), self.pair)
                for item in initial.infolist():
                    self.assertEqual(final.read(item.filename), initial.read(item.filename))
                    self.assertEqual(final.getinfo(item.filename).external_attr, item.external_attr)
            with self.assertRaises(FileExistsError):
                configure(source, destination, self.pair)
            with self.assertRaises(ValueError):
                configure(destination, self.root / ("again" + source.suffix), self.pair)

    def test_refuses_wrong_or_signed_device_archives(self):
        for kwargs in (dict(DevGramStandalone=False), dict(DevGramLocalConfigurationVersion=0),
                       dict(CFBundleIdentifier="org.other.app"), dict(CFBundleSupportedPlatforms=["iPhoneSimulator"]),
                       dict(extra=["embedded.mobileprovision"]), dict(extra=["_CodeSignature/CodeResources"]),
                       dict(extra=["devgramapi.plist"]), dict(extra=["../other"]), dict(extra=["TELEGRAM"])):
            source, _ = self.template(**kwargs)
            destination = self.root / "private.ipa"
            with self.subTest(kwargs=kwargs), self.assertRaises(ValueError):
                configure(source, destination, self.pair)
            self.assertFalse(destination.exists())

    def test_ci_can_only_use_a_synthetic_simulator_fixture(self):
        local = self.root / "private.json"
        local.write_text(json.dumps(self.pair))
        for device, fixture, success in ((True, False, False), (False, False, False),
                                         (True, True, False), (False, True, True)):
            source, root = self.template(device)
            destination = self.root / ("result" + source.suffix)
            args = ["--simulator-fixture"] if fixture else ["--configuration", str(local)]
            process = subprocess.run([sys.executable, str(CI / "configure_client.py"),
                                      str(source), str(destination), *args],
                                     capture_output=True, text=True, env=dict(os.environ, GITHUB_ACTIONS="true"))
            self.assertEqual(process.returncode == 0, success)
            self.assertEqual(destination.exists(), success)
            self.assertNotIn(self.pair["api_hash"], process.stdout + process.stderr)
            if success:
                with zipfile.ZipFile(destination) as final:
                    self.assertNotEqual(plistlib.loads(final.read(root + "DevGramAPI.plist")), self.pair)

    @unittest.skipUnless(sys.platform == "darwin", "Requires Apple Foundation")
    def test_native_app_configuration(self):
        # Compile the actual loader in a temporary Mac app. Start a fresh process
        # per case, since NSBundle caches its information dictionary.
        module = CI.parents[1] / "submodules/BuildConfig"
        bundle = self.root / "ConfigTest.app/Contents"
        (bundle / "MacOS").mkdir(parents=True)
        (bundle / "Resources").mkdir()
        binary = bundle / "MacOS/ConfigTest"
        resource = bundle / "Resources/DevGramAPI.plist"
        info = dict(CFBundleIdentifier="org.devgram.configtest", CFBundleExecutable=binary.name,
                    CFBundlePackageType="APPL", DevGramLocalConfigurationVersion=1)
        (bundle / "Info.plist").write_bytes(plistlib.dumps(info))
        main = self.root / "main.m"
        main.write_text("""
#import <BuildConfig/BuildConfig.h>
int main(void) {
    @autoreleasepool {
        BuildConfig *cfg = [[BuildConfig alloc] initWithBaseAppBundleId:@"org.devgram.configtest"];
        NSString *pair = [@"" stringByPaddingToLength:32 withString:@"a1" startingAtIndex:0];
        if (cfg.apiId == 234567 && [cfg.apiHash isEqual:pair]) return 0;
        if (cfg.apiId == 0 && [cfg.apiHash isEqual:@(APP_CONFIG_API_HASH)]) return 2;
        return 3;
    }
}
""")
        subprocess.run(["xcrun", "--sdk", "macosx", "clang", "-fobjc-arc", "-fblocks",
                        "-I", str(module / "PublicHeaders"), "-include", "Security/Security.h",
                        "-framework", "Foundation", "-framework", "Security", "-DAPP_CONFIG_API_ID=0",
                        '-DAPP_CONFIG_API_HASH="' + "0" * 32 + '"', '-DAPP_SPECIFIC_URL_SCHEME="devgram"',
                        "-DAPP_CONFIG_IS_INTERNAL_BUILD=true", "-DAPP_CONFIG_IS_APPSTORE_BUILD=false",
                        "-DAPP_CONFIG_APPSTORE_ID=0", "-DAPP_CONFIG_IS_ICLOUD_ENABLED=false",
                        "-DAPP_CONFIG_IS_SIRI_ENABLED=false", str(module / "Sources/BuildConfig.m"),
                        str(main), "-o", str(binary)], check=True)
        self.assertEqual(subprocess.run([str(binary)]).returncode, 2)
        for invalid in ({"api_hash": "0" * 32}, {"api_hash": "x" * 32}, {"api_hash": 1},
                        {"api_id": "234567 "}, {"api_id": "2147483648"}, {"api_id": "0"}):
            resource.write_bytes(plistlib.dumps({**self.pair, **invalid}))
            self.assertEqual(subprocess.run([str(binary)]).returncode, 2)
        resource.write_bytes(plistlib.dumps(self.pair, fmt=plistlib.FMT_BINARY))
        self.assertEqual(subprocess.run([str(binary)]).returncode, 0)
        del info["DevGramLocalConfigurationVersion"]
        (bundle / "Info.plist").write_bytes(plistlib.dumps(info))
        self.assertEqual(subprocess.run([str(binary)]).returncode, 2)


if __name__ == "__main__":
    unittest.main()
