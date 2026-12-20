"""The fake profiles CI builds with must cover every bundle the IPA contains.

BuildConfiguration.copy_profiles_from_directory copies a profile only when its
application-identifier is <team>.<bundle_id><suffix> for shadow-configuration.json;
a skipped profile surfaces as Bazel's "no such target
'@@build_configuration+//provisioning:<Name>.mobileprovision'".
"""

import json
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "build-system" / "Make"))

import BuildConfiguration  # noqa: E402

PROFILES = ROOT / "build-system" / "fake-codesigning" / "profiles"
CONFIGURATION = json.loads((ROOT / "build-system" / "shadow-configuration.json").read_text(encoding="utf-8"))
# Bundles CI builds: the app, plus the extension kept by keepNotificationServiceExtension.
REQUIRED_PROFILES = {"Telegram.mobileprovision", "NotificationService.mobileprovision"}


class FakeCodesigningTests(unittest.TestCase):
    def test_ci_configuration_gets_a_profile_for_every_built_bundle(self):
        # Arrange
        with tempfile.TemporaryDirectory() as destination:
            # Act
            BuildConfiguration.copy_profiles_from_directory(
                str(PROFILES), destination, CONFIGURATION["team_id"], CONFIGURATION["bundle_id"]
            )
            copied = {path.name for path in Path(destination).iterdir()}

        # Assert
        self.assertLessEqual(REQUIRED_PROFILES, copied)

    def test_notification_service_profile_shares_the_app_group(self):
        profile = BuildConfiguration.plistlib.loads(
            BuildConfiguration.run_executable_with_output(
                "openssl",
                arguments=["smime", "-inform", "der", "-verify", "-noverify",
                           "-in", str(PROFILES / "NotificationService.mobileprovision")],
                decode=False, stderr_to_stdout=False, check_result=True,
            )
        )
        bundle_id = CONFIGURATION["bundle_id"]
        self.assertEqual(
            profile["Entitlements"]["com.apple.security.application-groups"], [f"group.{bundle_id}"]
        )

    def test_ci_still_has_an_aps_environment(self):
        environment = BuildConfiguration.resolve_aps_environment_from_directory(
            str(PROFILES), CONFIGURATION["team_id"], CONFIGURATION["bundle_id"]
        )
        self.assertIsNotNone(environment)


if __name__ == "__main__":
    unittest.main()
