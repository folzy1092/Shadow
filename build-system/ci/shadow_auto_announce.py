#!/usr/bin/env python3
"""Announce a green master build to the BETA channel from CI, like Sonar's CI does.

The release notes come from the pushed commits: every line of a commit message
that starts with «НОВОЕ:» or «ИСПРАВЛЕНО:» (the notes format of
tools/shadow-announce.py, SHADOW_AGENT_MAP §5d). A push with no such line is an
internal build (CI, tests, docs) and is not announced. Stable stays manual:
Folzy checks the beta on the phone, then the build is announced again without
`--channel` (the worker's «Объявить сборку» or tools/shadow-announce.py).

    COMMITS_JSON='[{"message": "..."}]' BUILD_NUMBER=37030 APP_VERSION=13.2 \
    FORK_VERSION=2.3.4 TGFORK_RELEASE_TOKEN=… python3 build-system/ci/shadow_auto_announce.py

Writes only tgfork's shadow-update.json (`beta`): builds that read the copy in
the Shadow repo (≤ 34729) predate the beta channel. Never fails the build.
"""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parents[2]
TGFORK = "folzy1092/tgfork"
NEW = "НОВОЕ:"
FIXED = "ИСПРАВЛЕНО:"
# A commit message line that turns the auto-announcement off for the push.
SKIP_MARKER = "[no announce]"


def notes_from_messages(messages):
    """Notes lines out of commit messages: new first, then fixes, without duplicates, in push order."""
    new, fixed, seen = [], [], set()
    for message in messages:
        for raw in (message or "").splitlines():
            line = raw.strip().lstrip("-•*").strip()
            upper = line.upper()
            if upper.startswith(NEW):
                target = new
            elif upper.startswith(FIXED):
                target = fixed
            else:
                continue
            if not line.split(":", 1)[1].strip():
                continue
            key = line.casefold()
            if key in seen:
                continue
            seen.add(key)
            target.append(line)
    return new + fixed


def is_skipped(messages):
    return any(SKIP_MARKER in (message or "") for message in messages)


def announced_build(update):
    """The newest build shadow-update.json announces, beta or stable (builds run in parallel)."""
    builds = [update.get("build"), (update.get("stable") or {}).get("build"), (update.get("beta") or {}).get("build")]
    return max([value for value in builds if isinstance(value, int)], default=0)


def commit_messages(commits_json):
    try:
        commits = json.loads(commits_json or "[]")
    except json.JSONDecodeError:
        return []
    if not isinstance(commits, list):
        return []
    return [commit.get("message", "") for commit in commits if isinstance(commit, dict)]


def run(*args, cwd=None):
    subprocess.run(args, cwd=cwd, check=True)


def main() -> int:
    messages = commit_messages(os.environ.get("COMMITS_JSON"))
    if is_skipped(messages):
        print(f"{SKIP_MARKER} in the push — not announced")
        return 0
    notes = notes_from_messages(messages)
    if not notes:
        print("No НОВОЕ:/ИСПРАВЛЕНО: lines in the pushed commits — internal build, not announced")
        return 0
    token = os.environ.get("TGFORK_RELEASE_TOKEN", "")
    if not token:
        print("TGFORK_RELEASE_TOKEN is not set — not announced")
        return 0
    build = os.environ["BUILD_NUMBER"]
    fork = os.environ["FORK_VERSION"]
    version = f"{os.environ['APP_VERSION']}-{fork}"

    with tempfile.TemporaryDirectory(prefix="shadow-announce-") as directory:
        clone = Path(directory) / "tgfork"
        notes_path = Path(directory) / "notes.txt"
        notes_path.write_text("\n".join(notes) + "\n", encoding="utf-8")
        run("git", "clone", "--depth", "1", f"https://x-access-token:{token}@github.com/{TGFORK}.git", str(clone))
        announced = announced_build(json.loads((clone / "shadow-update.json").read_text(encoding="utf-8")))
        if announced >= int(build):
            print(f"Build {announced} is already announced — an older build does not take its place")
            return 0
        run("git", "config", "user.name", "Shadow CI", cwd=clone)
        run("git", "config", "user.email", "shadow-ci@users.noreply.github.com", cwd=clone)
        run(sys.executable, str(ROOT / "tools/shadow-announce.py"), "--build", build, "--version", version,
            "--title", f"Shadow {fork}", "--notes", str(notes_path), "--channel", "beta", str(clone))
        run("git", "add", "shadow-update.json", cwd=clone)
        if subprocess.run(["git", "diff", "--cached", "--quiet"], cwd=clone).returncode == 0:
            print("shadow-update.json already announces this build")
            return 0
        run("git", "commit", "-q", "-m", f"Shadow: auto-announce beta {version} (build {build}) [skip ci]", cwd=clone)
        for attempt in range(4):
            if subprocess.run(["git", "push", "-q", "origin", "HEAD:main"], cwd=clone).returncode == 0:
                print(f"Announced build {build} ({version}) to beta:")
                print("\n".join(notes))
                return 0
            time.sleep(5 * (attempt + 1))
            subprocess.run(["git", "pull", "-q", "--rebase", "origin", "main"], cwd=clone)
    print("::warning::Could not push the beta announcement to tgfork — announce it by hand")
    return 0


if __name__ == "__main__":
    sys.exit(main())
