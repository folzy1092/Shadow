#!/usr/bin/env python3
"""Rewrite a fake extension provisioning profile for Shadow's CI bundle id.

CI builds with build-system/shadow-configuration.json, whose bundle_id is
ph.telegra.Telegra (Telegram.mobileprovision was rewritten for it). The
extension profiles in build-system/fake-codesigning/profiles are upstream's,
issued for ph.telegra.Telegraph.<Extension>, and BuildConfiguration.py's
copy_profiles_from_directory skips any profile whose application-identifier is
not <team>.<bundle_id><suffix>, so Bazel then fails with:

    no such target '@@build_configuration+//provisioning:NotificationService.mobileprovision'

This rewrites the application-identifier, the App Group and the names, keeps
the SelfSigned developer certificate, and signs the plist with a throwaway key:
the build only decodes profiles (openssl smime -noverify), and the IPA is
re-signed when it is installed.

    python3 build-system/ci/make_fake_extension_profile.py \\
        build-system/fake-codesigning/profiles/NotificationService.mobileprovision \\
        --suffix .NotificationService
"""

import argparse
import json
import plistlib
import subprocess
import sys
import tempfile
import uuid
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
CONFIGURATION = REPO / "build-system" / "shadow-configuration.json"
SIGNER_SUBJECT = "/CN=ShadowFake"


def decode(profile: Path) -> dict:
    data = subprocess.run(
        ["openssl", "smime", "-inform", "der", "-verify", "-noverify", "-in", str(profile)],
        check=True, capture_output=True,
    ).stdout
    return plistlib.loads(data)


def rewrite(plist: dict, team_id: str, bundle_id: str, suffix: str) -> dict:
    entitlements = dict(plist["Entitlements"])
    entitlements["application-identifier"] = f"{team_id}.{bundle_id}{suffix}"
    if "com.apple.security.application-groups" in entitlements:
        entitlements["com.apple.security.application-groups"] = [f"group.{bundle_id}"]
    return {
        **plist,
        "Entitlements": entitlements,
        "Name": f"match AppStore {bundle_id}{suffix}",
        "UUID": str(uuid.uuid4()),
    }


def sign(plist: dict, destination: Path) -> None:
    with tempfile.TemporaryDirectory() as scratch:
        key, cert, body = (Path(scratch) / name for name in ("key.pem", "cert.pem", "body.plist"))
        subprocess.run(
            ["openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "3650",
             "-subj", SIGNER_SUBJECT, "-keyout", str(key), "-out", str(cert)],
            check=True, capture_output=True,
        )
        body.write_bytes(plistlib.dumps(plist, fmt=plistlib.FMT_XML))
        subprocess.run(
            ["openssl", "cms", "-sign", "-nodetach", "-binary", "-outform", "DER",
             "-signer", str(cert), "-inkey", str(key), "-in", str(body), "-out", str(destination)],
            check=True, capture_output=True,
        )


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("profile", type=Path, help="profile to rewrite in place")
    parser.add_argument("--suffix", required=True, help="bundle id suffix, e.g. .NotificationService")
    args = parser.parse_args()

    configuration = json.loads(CONFIGURATION.read_text(encoding="utf-8"))
    team_id, bundle_id = configuration["team_id"], configuration["bundle_id"]
    rewritten = rewrite(decode(args.profile), team_id, bundle_id, args.suffix)
    sign(rewritten, args.profile)
    print("make_fake_extension_profile:", rewritten["Entitlements"]["application-identifier"], "->", args.profile)
    return 0


if __name__ == "__main__":
    sys.exit(main())
