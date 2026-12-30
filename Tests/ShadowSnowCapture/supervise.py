#!/usr/bin/env python3
"""Bound simulator commands and finalize recordings without a background shell."""
import argparse
import os
import signal
import stat
import struct
import subprocess
import sys
import time


def signal_group(process, signum):
    try:
        os.killpg(process.pid, signum)
    except ProcessLookupError:
        pass


def group_exists(process):
    try:
        os.killpg(process.pid, 0)
    except ProcessLookupError:
        return False
    return True


def wait_group_gone(process, grace):
    deadline = time.monotonic() + grace
    while True:
        process.poll()  # reap the direct child; descendants must exit too
        if not group_exists(process):
            return True
        remaining = deadline - time.monotonic()
        if remaining <= 0:
            return False
        time.sleep(min(0.05, remaining))


def stop_group(process, grace):
    # A timeout is a diagnostic failure even if SIGTERM succeeds. Kill remaining
    # children in our new process group; never signal a runner-wide group.
    signal_group(process, signal.SIGTERM)
    if wait_group_gone(process, grace):
        return
    signal_group(process, signal.SIGKILL)
    if not wait_group_gone(process, grace):
        print("Timed-out process group did not disappear after SIGKILL",
              file=sys.stderr, flush=True)


MAX_MP4_BOXES = 4096
MAX_MP4_BYTES = 512 * 1024 * 1024


def mp4_boxes(stream, start, end, budget):
    """Read only finite box headers, refusing missing/truncated boundaries."""
    offset = start
    while offset < end:
        budget[0] -= 1
        if budget[0] < 0:
            raise ValueError("too many MP4 boxes")
        if end - offset < 8:
            raise ValueError("truncated MP4 header")
        stream.seek(offset)
        size, kind = struct.unpack(">I4s", stream.read(8))
        header_size = 8
        if size == 1:  # large-size box
            if end - offset < 16:
                raise ValueError("truncated large-size MP4 header")
            size = struct.unpack(">Q", stream.read(8))[0]
            header_size = 16
        if kind == b"uuid":
            header_size += 16
        # A zero-size box extends to EOF. It cannot prove a recorder finished
        # writing its payload, so do not accept it as finalized evidence here.
        if size < header_size or size > end - offset:
            raise ValueError(f"unfinished or invalid MP4 box {kind!r}")
        yield kind, offset + header_size, offset + size
        offset += size


def validate_mp4(path):
    """Check that the recording was structurally finalized, not that it decodes."""
    flags = os.O_RDONLY | getattr(os, "O_NONBLOCK", 0) | getattr(os, "O_NOFOLLOW", 0)
    with os.fdopen(os.open(path, flags), "rb") as stream:
        info = os.fstat(stream.fileno())
        if not stat.S_ISREG(info.st_mode) or not 0 < info.st_size <= MAX_MP4_BYTES:
            raise ValueError("missing, empty or oversized MP4")
        budget = [MAX_MP4_BOXES]
        has_ftyp = has_media = has_track = False
        for kind, start, end in mp4_boxes(stream, 0, info.st_size, budget):
            if kind == b"ftyp":
                if end - start < 8 or (end - start) % 4:
                    raise ValueError("invalid MP4 file type")
                has_ftyp = True
            elif kind == b"mdat":
                has_media |= end > start
            elif kind == b"moov":
                for child, child_start, child_end in mp4_boxes(stream, start, end, budget):
                    if child == b"trak":
                        # Check the immediate track boxes as well: a torn track
                        # header must not look like a complete movie.
                        track = list(mp4_boxes(stream, child_start, child_end, budget))
                        has_track |= bool(track)
        if not (has_ftyp and has_media and has_track):
            raise ValueError("MP4 missing ftyp, nonempty mdat or finalized moov/trak")


def finalize_recording(process, status, output, grace):
    # xcrun may exit while its recorder child continues writing. Wait briefly
    # for the entire owned group, not just its leader; explicitly fail and
    # clean it up if any member is still present.
    if not wait_group_gone(process, min(grace, 2)):
        print("Recorder left child processes after finalization; terminating them",
              file=sys.stderr, flush=True)
        stop_group(process, min(grace, 2))
        return 124
    if status not in (0, -signal.SIGINT, 128 + signal.SIGINT):
        return status
    try:
        validate_mp4(output)
    except (OSError, ValueError, struct.error) as error:
        print(f"Recording is not a finalized MP4: {error}",
              file=sys.stderr, flush=True)
        return 1
    return 0


def positive(value):
    value = float(value)
    if not 0 < value < float("inf"):
        raise argparse.ArgumentTypeError("must be a finite positive duration")
    return value


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--timeout", type=positive, required=True,
                        help="command runtime, or recording duration with --record")
    parser.add_argument("--record", action="store_true")
    parser.add_argument("--record-output", help="MP4 path to validate after the recorder exits")
    parser.add_argument("--grace", type=positive, default=10,
                        help="maximum time to finalize a recording after SIGINT")
    parser.add_argument("command", nargs=argparse.REMAINDER)
    args = parser.parse_args()
    command = args.command
    if command[:1] == ["--"]:
        command = command[1:]
    if not command:
        parser.error("command required")
    if args.record != bool(args.record_output):
        parser.error("--record and --record-output must be used together")
    # Shell async lists may inherit ignored SIGINT. Launch in a fresh session
    # from foreground Python so simctl can handle SIGINT and finalize the movie.
    process = subprocess.Popen(command, start_new_session=True)

    def interrupted(signum, _frame):
        raise SystemExit(128 + signum)

    previous = signal.signal(signal.SIGTERM, interrupted)
    try:
        try:
            status = process.wait(timeout=args.timeout)
        except subprocess.TimeoutExpired:
            if not args.record:
                print(f"Command timed out after {args.timeout:g}s: {command[0]}",
                      file=sys.stderr, flush=True)
                stop_group(process, min(args.grace, 2))
                return 124
            signal_group(process, signal.SIGINT)
            try:
                status = process.wait(timeout=args.grace)
            except subprocess.TimeoutExpired:
                print(f"Recording did not finalize within {args.grace:g}s after SIGINT",
                      file=sys.stderr, flush=True)
                stop_group(process, min(args.grace, 2))
                return 124
            # simctl versions may report interrupt status after finalization.
            # Even an exit of 0 requires a structurally finalized artifact.
            return finalize_recording(process, status, args.record_output, args.grace)
        if args.record:
            print("Recorder exited before the requested recording duration",
                  file=sys.stderr, flush=True)
            if group_exists(process):
                stop_group(process, min(args.grace, 2))
            return status or 1
        return status
    except (KeyboardInterrupt, SystemExit):
        stop_group(process, min(args.grace, 2))
        raise
    finally:
        signal.signal(signal.SIGTERM, previous)


if __name__ == "__main__":
    sys.exit(main())
