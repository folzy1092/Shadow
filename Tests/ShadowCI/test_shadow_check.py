"""Exercise the pre-build check against real Git history, including a shallow push."""
from contextlib import redirect_stderr, redirect_stdout
import importlib.util
import io
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location("shadow_check", ROOT / "tools/shadow-check.py")
check = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(check)


class ShadowCheckTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.repo = Path(directory.name) / "source"
        self.repo.mkdir()
        self.git("init", "-q")
        self.git("config", "user.name", "Test")
        self.git("config", "user.email", "test@example.invalid")
        (self.repo / "old.swift").write_text("let value = 1\n")
        (self.repo / "keep.py").write_text("raise Exception('must never execute')\n")
        (self.repo / ".gitignore").write_text("ignored.py\n")
        self.before = self.commit()

    def git(self, *args):
        return subprocess.check_output(["git", *args], cwd=self.repo, text=True).strip()

    def commit(self):
        self.git("add", "-A")
        self.git("commit", "--no-gpg-sign", "-qm", "test")
        return self.git("rev-parse", "HEAD")

    def run_check(self, *args):
        tools = self.repo / "tools"
        tools.mkdir()
        script = tools / "shadow-check.py"
        shutil.copyfile(ROOT / "tools/shadow-check.py", script)
        return subprocess.run([sys.executable, str(script), "--sources-only", *args],
                              cwd=self.repo, capture_output=True, text=True)

    def test_push_includes_earlier_commit_in_shallow_checkout(self):
        (self.repo / "early.py").write_text("if :\n")
        self.commit()
        (self.repo / "later.md").write_text("docs")
        self.commit()
        clone = self.repo.parent / "shallow"
        self.git("clone", "-q", "--depth=2", self.repo.as_uri(), str(clone))
        self.assertFalse(check.changed_sources(clone, "HEAD^"))
        base = check.github_base(clone, "push", {"before": self.before})
        sources = check.changed_sources(clone, base, include_untracked=False)
        self.assertEqual(sources, [clone / "early.py"])
        with redirect_stderr(io.StringIO()) as errors, redirect_stdout(io.StringIO()):
            self.assertFalse(check.check_sources(clone, sources))
        self.assertIn("early.py", errors.getvalue())

    def test_worktree_paths_and_ignored_or_deleted_files(self):
        renamed = self.repo / "путь с пробелом\n.swift"
        (self.repo / "old.swift").rename(renamed)
        self.git("add", "-A")
        (self.repo / "keep.py").unlink()
        (self.repo / "new.py").write_text("pass")
        (self.repo / "ignored.py").write_text("if :")
        (self.repo / "alias.swift").symlink_to(renamed)
        self.assertEqual(check.changed_sources(self.repo, "HEAD"), [self.repo / "new.py", renamed])
        self.assertEqual(check.changed_sources(self.repo, "HEAD", include_untracked=False), [renamed])

    def test_pull_request_and_manual_runs(self):
        event = {"pull_request": {"base": {"sha": self.before}}}
        self.assertEqual(check.github_base(self.repo, "pull_request", event), self.before)
        self.assertEqual(check.github_base(self.repo, "workflow_dispatch", {}), "HEAD^")

    def test_first_push_checks_every_tracked_source_without_executing_it(self):
        base = check.github_base(self.repo, "push", {"before": check.ZERO_SHA})
        self.assertEqual(check.changed_sources(self.repo, base), [self.repo / "keep.py", self.repo / "old.swift"])
        with redirect_stdout(io.StringIO()):
            self.assertTrue(check.check_sources(self.repo, [self.repo / "keep.py"]))

    def test_invalid_base_does_not_pass_as_an_empty_diff(self):
        with self.assertRaises(ValueError):
            check.github_base(self.repo, "push", {"before": "--bad"})
        result = self.run_check("--base", "missing")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("missing", result.stderr)

    @unittest.skipUnless(shutil.which("swiftc"), "Swift compiler unavailable")
    def test_swift_syntax_failure_stops_the_check(self):
        (self.repo / "broken.swift").write_text("func broken( {\n")
        result = self.run_check()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("broken.swift:1", result.stderr)
        self.assertIn("1 failed", result.stdout)


if __name__ == "__main__":
    unittest.main()
