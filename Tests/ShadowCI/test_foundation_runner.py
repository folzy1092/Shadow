import importlib.util
from pathlib import Path
import threading
import unittest

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location("shadow_foundation_runner", ROOT / "build-system/ci/test_shadow_foundation.py")
runner = importlib.util.module_from_spec(spec)
spec.loader.exec_module(runner)


class FoundationRunnerTests(unittest.TestCase):
    def test_compiles_overlap_but_execution_is_serial_and_ordered(self):
        both = threading.Barrier(2)
        compiled, ran = [], []
        main_thread = threading.get_ident()
        lock = threading.Lock()

        def compile_case(case):
            if case in (1, 2):
                both.wait(timeout=5)
            with lock:
                compiled.append(case)
            return case

        def run_case(case):
            self.assertEqual(threading.get_ident(), main_thread)
            ran.append(case)

        runner.compile_and_run([1, 2, 3, 4], compile_case, run_case, 2)
        self.assertEqual(sorted(compiled), [1, 2, 3, 4])
        self.assertEqual(ran, [1, 2, 3, 4])

    def test_failure_does_not_run_or_schedule_the_remaining_suite(self):
        for fail_in in ("compile", "run"):
            with self.subTest(fail_in=fail_in):
                compiled, ran = [], []

                def compile_case(case):
                    compiled.append(case)
                    if fail_in == "compile" and case == 2:
                        raise ValueError("expected failure")
                    return case

                def run_case(case):
                    if fail_in == "run" and case == 2:
                        raise ValueError("expected failure")
                    ran.append(case)

                with self.assertRaisesRegex(ValueError, "expected failure"):
                    runner.compile_and_run([1, 2, 3, 4, 5], compile_case, run_case, 2)
                self.assertEqual(ran, [1])
                self.assertFalse(set(compiled) & {4, 5})

    def test_single_worker_and_empty_input(self):
        order = []
        runner.compile_and_run([], lambda case: self.fail(), self.fail, 2)
        runner.compile_and_run([1, 2], lambda case: order.append(("compile", case)) or case,
                               lambda case: order.append(("run", case)), 1)
        self.assertEqual(order, [("compile", 1), ("run", 1), ("compile", 2), ("run", 2)])
        with self.assertRaises(ValueError):
            runner.compile_and_run([], self.fail, self.fail, 0)
