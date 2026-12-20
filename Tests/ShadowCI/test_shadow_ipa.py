import importlib.util
from pathlib import Path
import plistlib
import tempfile
import unittest
from zipfile import ZipFile, ZipInfo

spec = importlib.util.spec_from_file_location("shadow_ipa", Path(__file__).resolve().parents[2] / "build-system/ci/shadow_ipa.py")
ipa = importlib.util.module_from_spec(spec)
spec.loader.exec_module(ipa)


class ReleaseTests(unittest.TestCase):
    def fixture(self, path, extension=True, suffix=".NotificationService"):
        with ZipFile(path, "w") as archive:
            for folder in [ipa.APP] + ([ipa.PLUGINS + "NotificationServiceExtensionv1.appex/"] if extension else []):
                archive.writestr(folder + "Info.plist", plistlib.dumps({
                    "CFBundleVersion": "7", "CFBundleIdentifier": "test.app" + (suffix if folder != ipa.APP else ""),
                    "CFBundleExecutable": "Binary", "NSExtension": {"NSExtensionPointIdentifier": "com.apple.usernotifications.service"},
                }))
                binary = ZipInfo(folder + "Binary")
                binary.external_attr = 0o100755 << 16
                archive.writestr(binary, b"executable")

    def test_canonical_plugin(self):
        with tempfile.TemporaryDirectory() as tmp:
            src, dest = Path(tmp) / "in.ipa", Path(tmp) / "Shadow.ipa"
            self.fixture(src)
            ipa.prepare(src, dest, 7)
            with ZipFile(dest) as result:
                self.assertEqual(ipa.validate(result, "7"), ipa.SERVICE)
                self.assertEqual(result.read(ipa.SERVICE + "Binary"), b"executable")
                self.assertEqual(result.getinfo(ipa.SERVICE + "Binary").external_attr >> 16, 0o100755)

    def test_refuse_missing_wrong_or_stale(self):
        with tempfile.TemporaryDirectory() as tmp:
            src, dest = Path(tmp) / "in.ipa", Path(tmp) / "Shadow.ipa"
            for options, build in [({"extension": False}, 7), ({"suffix": ".Share"}, 7), ({}, 8)]:
                self.fixture(src, **options)
                with self.assertRaises(ValueError):
                    ipa.prepare(src, dest, build)
                self.assertFalse(dest.exists())
