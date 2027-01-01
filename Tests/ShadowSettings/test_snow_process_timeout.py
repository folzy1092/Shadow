"""Regression tests for the disposable visual harness process supervision."""
import importlib.util
import os
from pathlib import Path
import signal
import struct
import subprocess
import sys
import tempfile
import time
import unittest

SUPERVISE = Path(__file__).resolve().parents[1] / "ShadowSnowCapture" / "supervise.py"

spec = importlib.util.spec_from_file_location("snow_supervise", SUPERVISE)
supervise = importlib.util.module_from_spec(spec)
spec.loader.exec_module(supervise)


def box(kind, payload, large=False):
    if large:
        return struct.pack(">I4sQ", 1, kind, len(payload) + 16) + payload
    return struct.pack(">I4s", len(payload) + 8, kind) + payload


FTYP = box(b"ftyp", b"isom" + b"\0" * 4 + b"isom")
MDAT = box(b"mdat", b"video-data", large=True)
TRAK = box(b"trak", box(b"tkhd", b"track"))
MOOV = box(b"moov", TRAK)
MOVIE = FTYP + box(b"free", b"") + MDAT + MOOV


class SnowRecordingArtifactTests(unittest.TestCase):
    def validate(self, data):
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / "record.mp4"
            path.write_bytes(data)
            supervise.validate_mp4(path)

    def test_complete_movie_with_large_size_mdat(self):
        self.validate(MOVIE)
        # Ordinary MP4 can place the movie metadata before the payload too.
        self.validate(FTYP + MOOV + MDAT)

    def test_rejects_empty_missing_and_truncated_movie_boxes(self):
        cases = [b"", FTYP, FTYP + MDAT, FTYP + box(b"mdat", b"") + MOOV,
                 MOVIE[:-1], MOVIE + b"tail", FTYP + MDAT + box(b"moov", b""),
                 FTYP + MDAT + box(b"moov", box(b"trak", b"")),
                 FTYP + MDAT + box(b"moov", box(b"trak", box(b"tkhd", b"x")[:-1])),
                 FTYP + struct.pack(">I4s", 0, b"mdat") + b"unbounded" + MOOV]
        for data in cases:
            with self.subTest(data=data):
                with self.assertRaises(ValueError):
                    self.validate(data)

    def test_bounds_number_of_boxes(self):
        with self.assertRaisesRegex(ValueError, "too many"):
            self.validate(box(b"free", b"") * supervise.MAX_MP4_BOXES + MOVIE)


@unittest.skipUnless(os.name == "posix", "simctl process-group supervision is POSIX")
class SnowProcessTimeoutTests(unittest.TestCase):
    def invoke(self, source, *args, record_bytes=None):
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / "record.mp4"
            args = list(args)
            if "--record" in args:
                args.extend(["--record-output", str(path)])
                if record_bytes is not None:
                    source = (f"from pathlib import Path; Path({str(path)!r}).write_bytes({record_bytes!r}); "
                              + source)
            return subprocess.run([sys.executable, "-B", str(SUPERVISE), *args, "--",
                                   sys.executable, "-c", source],
                                  capture_output=True, text=True, timeout=8)

    def test_normal_status_is_not_masked(self):
        self.assertEqual(self.invoke("raise SystemExit(7)", "--timeout", "2").returncode, 7)
        self.assertEqual(self.invoke("print('done')", "--timeout", "2").returncode, 0)

    def test_timeout_terminates_stubborn_child(self):
        started = time.monotonic()
        result = self.invoke("import signal,time; signal.signal(signal.SIGTERM,signal.SIG_IGN); "
                             "print('started',flush=True); time.sleep(60)",
                             "--timeout", "0.5", "--grace", "0.2")
        self.assertEqual(result.returncode, 124, result.stderr)
        self.assertIn("started", result.stdout)
        self.assertIn("timed out", result.stderr)
        self.assertLess(time.monotonic() - started, 5)

    def test_timeout_cleans_up_descendant_even_when_leader_exits(self):
        started = time.monotonic()
        # The descendant inherits the captured pipe. subprocess.run would block
        # on that pipe if supervisor only terminated the process-group leader.
        child = ("import signal,time; signal.signal(signal.SIGTERM,signal.SIG_IGN); "
                 "print('descendant',flush=True); time.sleep(60)")
        source = ("import subprocess,sys,time; subprocess.Popen([sys.executable,'-c',"
                  + repr(child) + "]); time.sleep(60)")
        result = self.invoke(source, "--timeout", "0.5", "--grace", "0.2")
        self.assertEqual(result.returncode, 124, result.stderr)
        self.assertIn("descendant", result.stdout)
        self.assertLess(time.monotonic() - started, 5)

    def test_recording_receives_sigint_and_finishes(self):
        result = self.invoke("import signal,time,sys; "
                             "signal.signal(signal.SIGINT, lambda *_: (print('finalized',flush=True),sys.exit(0))); "
                             "time.sleep(60)", "--record", "--timeout", "0.5", "--grace", "1",
                             record_bytes=MOVIE)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("finalized", result.stdout)

    def test_interrupt_status_only_accepts_a_finalized_mp4(self):
        for status in ("default", "130", "0"):
            if status == "default":
                source = "import signal,time; signal.signal(signal.SIGINT,signal.SIG_DFL); time.sleep(60)"
            else:
                source = (f"import signal,time,sys; signal.signal(signal.SIGINT,lambda *_:sys.exit({status})); "
                          "time.sleep(60)")
            for contents, expected in ((MOVIE, 0), (MOVIE[:-1], 1), (b"", 1)):
                with self.subTest(status=status, complete=contents==MOVIE):
                    result = self.invoke(source, "--record", "--timeout", "0.25",
                                         "--grace", "0.5", record_bytes=contents)
                    self.assertEqual(result.returncode, expected, result.stderr)
                    if expected:
                        self.assertIn("not a finalized MP4", result.stderr)

    def test_record_leader_exits_but_stubborn_descendant_is_not_success(self):
        code = ("import signal,time; signal.signal(signal.SIGINT,signal.SIG_IGN); "
                "signal.signal(signal.SIGTERM,signal.SIG_IGN); "
                "print('recorder child',flush=True); time.sleep(60)")
        source = ("import subprocess,sys,time,signal; "
                  "signal.signal(signal.SIGINT,lambda *_:sys.exit(0)); "
                  "subprocess.Popen([sys.executable,'-c'," + repr(code) + "]); time.sleep(60)")
        started = time.monotonic()
        result = self.invoke(source, "--record", "--timeout", "0.5", "--grace", "0.3",
                             record_bytes=MOVIE)
        self.assertEqual(result.returncode, 124, result.stderr)
        self.assertIn("recorder child", result.stdout)
        self.assertIn("left child processes", result.stderr)
        self.assertLess(time.monotonic() - started, 5)

    def test_early_recording_exit_is_not_success(self):
        self.assertNotEqual(self.invoke("pass", "--record", "--timeout", "1").returncode, 0)

    def test_stuck_recording_killed_after_sigint_and_term(self):
        started = time.monotonic()
        result = self.invoke("import signal,time; signal.signal(signal.SIGINT,signal.SIG_IGN); "
                             "signal.signal(signal.SIGTERM,signal.SIG_IGN); "
                             "print('recording',flush=True); time.sleep(60)",
                             "--record", "--timeout", "0.5", "--grace", "0.2")
        self.assertEqual(result.returncode, 124, result.stderr)
        self.assertIn("recording", result.stdout)
        self.assertIn("did not finalize", result.stderr)
        self.assertLess(time.monotonic() - started, 5)


if __name__ == "__main__":
    unittest.main()
