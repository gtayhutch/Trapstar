#!/usr/bin/env python3
"""Runs the headless Godot tests and prints one line per test.

Usage:
    python tools/run_tests.py                 # every tests/test_*.gd
    python tools/run_tests.py settings metro  # only these (with or without the test_ prefix)

The Godot binary comes from --godot, the GODOT environment variable, or "godot" on PATH.
Each test runs with --fixed-fps 60 so frame-counted waits are the same on every machine,
and saves go to user://test/ (see systems/run_mode.gd), never the player's saves.

A test fails when it exits non-zero, times out, never prints its PASS line, or logs a
script error (a compile error or a crash inside a coroutine can otherwise look like a pass).
Logs are kept in .godot/test_logs/.
"""

import argparse
import os
import re
import shutil
import subprocess
import sys
import time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LOG_DIR = os.path.join(ROOT, ".godot", "test_logs")
BAD_LINES = re.compile(r"SCRIPT ERROR|Parse Error|Failed to load script|Compile Error")
PASS_LINE = re.compile(r"^PASS \(0 failures\)", re.M)


def find_godot(arg: str | None) -> str:
    if arg:
        # An explicit --godot must exist: falling back to another binary would hide a typo.
        if os.path.isfile(arg) or shutil.which(arg):
            return arg
        sys.exit(f"--godot {arg}: not found")
    for candidate in (os.environ.get("GODOT"), "godot", "godot4"):
        if candidate and (os.path.isfile(candidate) or shutil.which(candidate)):
            return candidate
    sys.exit("Godot not found: pass --godot PATH or set GODOT.")


def test_names(wanted: list[str]) -> list[str]:
    tests_dir = os.path.join(ROOT, "tests")
    found = sorted(f[:-3] for f in os.listdir(tests_dir) if f.startswith("test_") and f.endswith(".gd"))
    if not wanted:
        return found
    names = []
    for w in wanted:
        w = os.path.basename(w.replace("\\", "/"))  # tests/test_x.gd works too
        name = w if w.startswith("test_") else "test_" + w
        name = name.removesuffix(".gd")
        if name not in found:
            sys.exit(f"No such test: {name}")
        names.append(name)
    return names


def run(godot: str, name: str, timeout: int) -> tuple[bool, str, float]:
    cmd = [godot, "--headless", "--path", ROOT, "--fixed-fps", "60", "-s", f"res://tests/{name}.gd"]
    start = time.time()
    try:
        proc = subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True, timeout=timeout,
                              encoding="utf-8", errors="replace")
        out = proc.stdout + proc.stderr
        code = proc.returncode
    except subprocess.TimeoutExpired as e:
        def text(v):
            return v.decode("utf-8", "replace") if isinstance(v, bytes) else (v or "")
        out = text(e.stdout) + text(e.stderr)
        out += f"\n[run_tests] timed out after {timeout}s\n"
        code = None
    took = time.time() - start
    with open(os.path.join(LOG_DIR, name + ".log"), "w", encoding="utf-8") as f:
        f.write(out)
    fails = [l.strip() for l in out.splitlines() if l.lstrip().startswith("FAIL")]
    bad = [l.strip() for l in out.splitlines() if BAD_LINES.search(l)]
    if code is None:
        return False, "timed out", took
    if code != 0:
        return False, (fails[0] if fails else f"exit code {code}"), took
    if bad:
        return False, "script error: " + bad[0], took
    if not PASS_LINE.search(out):
        return False, "no PASS line (did the test finish?)", took
    return True, "", took


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("tests", nargs="*")
    ap.add_argument("--godot")
    ap.add_argument("--timeout", type=int, default=400, help="seconds per test (default 400)")
    args = ap.parse_args()
    godot = find_godot(args.godot)
    os.makedirs(LOG_DIR, exist_ok=True)
    failed = []
    for name in test_names(args.tests):
        ok, why, took = run(godot, name, args.timeout)
        print(f"{'ok  ' if ok else 'FAIL'} {name:<24} {took:6.1f}s  {why}", flush=True)
        if not ok:
            failed.append(name)
    print(f"\n{'All tests passed' if not failed else str(len(failed)) + ' failed: ' + ', '.join(failed)}"
          f" (logs in {os.path.relpath(LOG_DIR, ROOT)})")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
