#!/usr/bin/env python3
"""Check changed sources and run Shadow's pre-build tests without building an IPA."""
import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import traceback

ROOT = Path(__file__).resolve().parents[1]
ZERO_SHA = "0" * 40


def github_base(root, event_name, event):
    if event_name == "workflow_dispatch":
        return "HEAD^"
    if event_name == "pull_request":
        # The checkout is the merge result, not the contributor's branch tip.
        return event["pull_request"]["base"]["sha"]
    if event_name != "push":
        raise ValueError(f"Unexpected event: {event_name}")
    before = event["before"]
    if not re.fullmatch(r"[0-9a-f]{40}", before):
        raise ValueError("Invalid push base SHA")
    # Diagnostics checks out only two commits. A longer push needs its old
    # tip, but none of the intervening history or additional submodules.
    if before != ZERO_SHA and subprocess.run(
        ["git", "cat-file", "-e", before + "^{commit}"], cwd=root, stderr=subprocess.DEVNULL
    ).returncode:
        subprocess.run(["git", "fetch", "--no-tags", "--depth=1", "--no-recurse-submodules",
                        "origin", before], cwd=root, check=True)
    return before


def changed_sources(root, base, include_untracked=True):
    def paths(*args):
        output = subprocess.check_output(
            ["git", *args, "-z", "--", "*.swift", "*.py"], cwd=root
        )
        return {os.fsdecode(name) for name in output.split(b"\0") if name}

    if base == ZERO_SHA:  # First push of a new branch.
        names = paths("ls-files", "--cached")
    else:
        commit = subprocess.check_output(
            ["git", "rev-parse", "--verify", "--end-of-options", base + "^{commit}"],
            cwd=root, text=True,
        ).strip()
        names = paths("diff", "--name-only", "--no-renames", "--diff-filter=AMT", commit)
    if include_untracked:
        names.update(paths("ls-files", "--others", "--exclude-standard"))
    return [root / name for name in sorted(names)
            if not (root / name).is_symlink() and (root / name).is_file()]


def check_sources(root, sources):
    failures = 0
    for path in sources:
        print(f"Checking {str(path.relative_to(root))!r}", flush=True)
        if path.suffix == ".swift":
            if subprocess.run(["swiftc", "-frontend", "-parse", str(path)], cwd=root).returncode:
                failures += 1
        else:
            try:
                compile(path.read_bytes(), str(path), "exec")
            except SyntaxError as error:
                sys.stderr.writelines(traceback.format_exception_only(type(error), error))
                failures += 1
    print(f"Checked {len(sources)} changed sources, {failures} failed.", flush=True)
    return failures == 0


def run_tests():
    for suite in ("ShadowCI", "ShadowSettings", "ShadowVisualSettings"):
        print(f"Running Tests/{suite}", flush=True)
        subprocess.run([sys.executable, "-B", "-m", "unittest", "discover", "-s", f"Tests/{suite}"],
                       cwd=ROOT, check=True)
    for suite in ("foundation", "postbox"):
        print(f"Running Swift {suite} tests", flush=True)
        subprocess.run([sys.executable, "-B", f"build-system/ci/test_shadow_{suite}.py"],
                       cwd=ROOT, check=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    base = parser.add_mutually_exclusive_group()
    base.add_argument("--base", default="HEAD", help="compare the working tree to this commit (default: HEAD)")
    base.add_argument("--github", action="store_true", help="use the GitHub Actions event's base commit")
    parser.add_argument("--sources-only", action="store_true", help="only check changed Swift and Python syntax")
    args = parser.parse_args()
    ref = args.base
    if args.github:
        event = json.loads(Path(os.environ["GITHUB_EVENT_PATH"]).read_text(encoding="utf-8"))
        ref = github_base(ROOT, os.environ["GITHUB_EVENT_NAME"], event)
    sources = changed_sources(ROOT, ref, include_untracked=not args.github)
    if not check_sources(ROOT, sources):
        return 1
    if not args.sources_only:
        run_tests()
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, subprocess.CalledProcessError, ValueError, KeyError) as error:
        sys.exit(f"Shadow check failed: {error}")
