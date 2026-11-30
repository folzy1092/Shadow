"""CI's beta auto-announcement (build-system/ci/shadow_auto_announce.py)."""
import importlib.util
import json
from pathlib import Path
import unittest


ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location("shadow_auto_announce", ROOT / "build-system/ci/shadow_auto_announce.py")
announce = importlib.util.module_from_spec(spec)
spec.loader.exec_module(announce)

spec = importlib.util.spec_from_file_location("shadow_announce", ROOT / "tools/shadow-announce.py")
script = importlib.util.module_from_spec(spec)
spec.loader.exec_module(script)


class AutoAnnounceTests(unittest.TestCase):
    def test_notes_come_from_typed_lines_new_first(self):
        messages = [
            "fix: Shadow 2.3.4: something\n\nИСПРАВЛЕНО: Файл вставляется\nCo-Authored-By: x",
            "feat: thing\n\n- НОВОЕ: Тумблер | Призрак\nИСПРАВЛЕНО: файл вставляется\n",
        ]
        self.assertEqual(announce.notes_from_messages(messages), ["НОВОЕ: Тумблер | Призрак", "ИСПРАВЛЕНО: Файл вставляется"])

    def test_untyped_and_empty_lines_are_not_notes(self):
        self.assertEqual(announce.notes_from_messages(["ci: bump\n\nnothing here", "ИСПРАВЛЕНО:   ", None]), [])

    def test_notes_parse_like_the_announce_script(self):
        new, fixed, _ = script.parse_notes("\n".join(announce.notes_from_messages(["НОВОЕ: А | Б\nИСПРАВЛЕНО: В"])))
        self.assertEqual(new, [{"text": "А", "where": "Б"}])
        self.assertEqual(fixed, ["В"])

    def test_skip_marker(self):
        self.assertTrue(announce.is_skipped(["fix: x [no announce]\n\nИСПРАВЛЕНО: y"]))
        self.assertFalse(announce.is_skipped(["fix: x\n\nИСПРАВЛЕНО: y"]))

    def test_commit_messages_tolerate_bad_json(self):
        self.assertEqual(announce.commit_messages(json.dumps([{"message": "a"}, {"id": 1}, "x"])), ["a", ""])
        self.assertEqual(announce.commit_messages("not json"), [])
        self.assertEqual(announce.commit_messages(None), [])

    def test_an_older_build_does_not_replace_a_newer_announcement(self):
        self.assertEqual(announce.announced_build({"build": 37023, "stable": {"build": 37023}, "beta": {"build": 37030}}), 37030)
        self.assertEqual(announce.announced_build({}), 0)

    def test_workflow_runs_it_after_the_tgfork_mirror(self):
        workflow = (ROOT / ".github/workflows/build.yml").read_text(encoding="utf-8")
        self.assertIn("id: mirror", workflow)
        step = workflow[workflow.index("- name: Announce to beta"):]
        step = step[:step.index("- name: Upload debugging symbols")]
        self.assertIn("steps.mirror.outcome == 'success'", step)
        self.assertIn("toJSON(github.event.commits)", step)
        self.assertIn("build-system/ci/shadow_auto_announce.py", step)


if __name__ == "__main__":
    unittest.main()
