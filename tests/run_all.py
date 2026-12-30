#!/usr/bin/env python3
"""Run every check in tests/ and exit with 1 if any of them fails.

    python3 tests/run_all.py                          # everything, 4 at a time
    python3 tests/run_all.py smoke pause_menu         # only the runs whose name contains one of these
    python3 tests/run_all.py --shard 2/4              # the second quarter (CI splits the work this way)
    python3 tests/run_all.py --list                   # show the runs without starting them

Godot is taken from --godot, then $GODOT, then "godot" on the PATH. Import the project first
(godot --headless --import).

A run fails when the check exits with something other than 0, takes too long, or prints a script
error (a script that breaks half way can otherwise still end with 0).

Your own settings, wheel calibration and lap records are neither read nor changed: tests/check.gd,
which every check is built on, keeps saved files in a temporary folder. This script also gives every
run its own user:// folder, because Godot itself writes logs and caches there.

New files named *_check.gd or *_test.gd are picked up by themselves. Add them to OPTIONS only when
they need arguments or a fixed frame rate.
"""

import argparse
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path

TESTS = Path(__file__).resolve().parent
PROJECT = TESTS.parent

HEADLESS = ["--headless"]
FIXED = ["--headless", "--fixed-fps", "120"]
RENDERER = ["--rendering-driver", "opengl3", "--rendering-method", "gl_compatibility"]
TIMEOUT = 400  # seconds, for one run; only for a check that hangs, the others stop themselves (tests/check.gd)
SCRIPT_ERROR = re.compile(r"SCRIPT ERROR|Parse Error|Failed to load script")

TRACKS = sorted(p.stem for p in (PROJECT / "resources/tracks").glob("*.tres") if p.stem != "track_catalog")


def drive(*extra):
    """One lap by the autopilot on every circuit."""
    return {t: ["300", "rwd", t, "gp1", "medium", "1", *extra] for t in TRACKS}


# Per check: engine options, and the runs as {label: arguments}. Default: headless, one run, no arguments.
OPTIONS = {
    "smoke_test": (FIXED, {**drive(), "grass": ["60", "rwd", "grass"], "grass-awd": ["60", "awd", "grass"]}),
    "keyboard_drive_test": (FIXED, drive()),
    # 1.0 = drive exactly at the line's limit and stay on; 1.2 = has to run off
    "speed_line_check": (FIXED, {**drive("1.0"), "too-fast": ["300", "rwd", "it-1922", "gp1", "medium", "1", "1.2"]}),
    # This one filters on the circuit's id, which differs from the file name for the test circuit
    "containment_check": (FIXED, {t: ["test" if t == "test_circuit" else t] for t in TRACKS}),
    "ai_race_test": (FIXED, {"": ["it-1922", "9", "2", "1"]}),
    "car_pace_check": (FIXED, {"": []}),
    "tyre_wear_check": (FIXED, {"": ["400", "rwd", "it-1922", "gp1", "medium", "2"]}),
    "drivetrain_records_check": (FIXED, {"": []}),
    "track_limits_check": (FIXED, {"": []}),
    "race_penalty_check": (FIXED, {"": []}),
    "engine_audio_check": (FIXED, {"": []}),
    "car_damage_check": (FIXED, {"": []}),
    "straight_mode_check": (FIXED, {"": []}),
    "overtake_mode_check": (FIXED, {"": []}),
    "race_setup_check": (FIXED, {"": []}),
    "career_check": (FIXED, {"": []}),
    "split_screen_check": (FIXED, {"": []}),
    "split_seats_check": (FIXED, {"": []}),
    "surface_warning_check": (FIXED, {"": []}),
    "top_speed_check": (FIXED, {"": []}),
    # The headless renderer does not keep object positions
    "trackside_check": (RENDERER, {"": []}),
}

# Rough seconds per run, only used to divide the work evenly
SECONDS = {"car_pace_check": 125, "ai_race_test": 100, "trackside_check": 45, "online_check": 45, "elevation_check": 40}


def all_runs():
    runs = []
    for script in sorted(TESTS.glob("*.gd")):
        if not script.stem.endswith(("_check", "_test")):
            continue
        engine, variants = OPTIONS.get(script.stem, (HEADLESS, {"": []}))
        target = [f"res://tests/{script.stem}.tscn"]
        for label, args in variants.items():
            name = f"{script.stem}:{label}" if label else script.stem
            runs.append((name, engine, target + (["--", *args] if args else [])))
    missing = set(OPTIONS) - {name.split(":")[0] for name, _, _ in runs}
    if missing:
        sys.exit(f"In OPTIONS but not in tests/: {', '.join(sorted(missing))}")
    return runs


def take_shard(runs, spec):
    index, count = (int(x) for x in spec.split("/"))
    if not 1 <= index <= count:
        sys.exit(f"Bad shard: {spec}")
    shards = [[0, []] for _ in range(count)]
    for run in sorted(runs, key=lambda r: (-SECONDS.get(r[0].split(":")[0], 25), r[0])):
        lightest = min(shards, key=lambda s: s[0])
        lightest[0] += SECONDS.get(run[0].split(":")[0], 25)
        lightest[1].append(run)
    return shards[index - 1][1]


def execute(godot, name, engine, target):
    command = [godot, *engine, "--path", str(PROJECT), *target]
    if engine is RENDERER and sys.platform.startswith("linux") and not os.environ.get("DISPLAY"):
        command = ["xvfb-run", "-a", *command]
    started = time.monotonic()
    with tempfile.TemporaryDirectory(prefix="racinggp-", ignore_cleanup_errors=True) as home:
        # Where Godot keeps user:// on Linux, Windows and macOS
        env = {**os.environ, "XDG_DATA_HOME": home, "APPDATA": home}
        if sys.platform == "darwin":
            env["HOME"] = home
        log = Path(home, "output.log")
        with log.open("wb") as out:
            process = subprocess.Popen(command, stdout=out, stderr=subprocess.STDOUT, env=env, start_new_session=True)
            reason = wait(process, log, started)
        output = log.read_text("utf-8", "replace")
    return name, reason, time.monotonic() - started, output


def wait(process, log, started):
    """Wait for the end of a run. Returns why it failed, or "" when it passed."""
    while True:
        try:
            code = process.wait(2)
        except subprocess.TimeoutExpired:
            code = None
        # A check whose script is broken never quits by itself, so do not wait for the time limit
        if SCRIPT_ERROR.search(log.read_text("utf-8", "replace")):
            reason = "script error"
        elif code is not None:
            return f"exit code {code}" if code else ""
        elif time.monotonic() - started > TIMEOUT:
            reason = f"no result after {TIMEOUT} s"
        else:
            continue
        if code is None:
            stop(process)
        return reason


def stop(process):
    """End the run and, on Linux, the Godot behind xvfb-run."""
    if hasattr(os, "killpg"):
        os.killpg(process.pid, 9)
    else:
        process.kill()
    process.wait()


def main():
    sys.stdout.reconfigure(encoding="utf-8")
    parser = argparse.ArgumentParser(description="Run the checks in tests/.")
    parser.add_argument("filter", nargs="*", help="only runs whose name contains one of these")
    parser.add_argument("--godot", default=os.environ.get("GODOT", "godot"))
    parser.add_argument("--jobs", type=int, default=4)
    parser.add_argument("--shard", help="N/M: only the Nth of M parts")
    parser.add_argument("--logs", type=Path, help="also keep the output of every run in this folder")
    parser.add_argument("--list", action="store_true")
    options = parser.parse_args()

    runs = [r for r in all_runs() if not options.filter or any(f in r[0] for f in options.filter)]
    if options.shard:
        runs = take_shard(runs, options.shard)
    if not runs:
        sys.exit("Nothing to run")
    if options.list:
        print("\n".join(name for name, _, _ in runs))
        return
    godot = shutil.which(options.godot)
    if not godot:
        sys.exit(f"Godot not found: {options.godot} (use --godot or $GODOT)")

    if options.logs:
        options.logs.mkdir(parents=True, exist_ok=True)
    failed = []
    with ThreadPoolExecutor(options.jobs) as pool:
        jobs = [pool.submit(execute, godot, *run) for run in runs]
        for job in as_completed(jobs):
            name, reason, seconds, output = job.result()
            print(f"{'FAIL' if reason else 'ok  '}  {name}  {seconds:.0f} s  {reason}".rstrip(), flush=True)
            if options.logs:
                (options.logs / f"{name.replace(':', '.')}.log").write_text(output, "utf-8")
            if reason:
                failed.append((name, reason, output))

    for name, reason, output in failed:
        print(f"\n===== {name}: {reason} =====\n{output}")
    print(f"\n{len(runs) - len(failed)} of {len(runs)} passed")
    if failed:
        print("Failed: " + ", ".join(sorted(name for name, _, _ in failed)))
    summary = os.environ.get("GITHUB_STEP_SUMMARY")
    if summary:
        with open(summary, "a", encoding="utf-8") as f:
            f.write(f"{len(runs) - len(failed)} of {len(runs)} passed\n\n")
            f.writelines(f"- ❌ `{name}`: {reason}\n" for name, reason, _ in failed)
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
