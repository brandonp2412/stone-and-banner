#!/usr/bin/env python3
"""Device perf test for the dice stutter on an idle adaptive display.

python3 tool/profile_dice_roll.py 10.66.66.3:5555

Exit codes: 0 pass, 1 the dice stutter again, 2 the run proves nothing.
Installs beside the real app under its own ID and removes itself afterwards.
"""
import argparse
import base64
import json
import pathlib
import statistics
import subprocess
import sys
import threading

ROOT = pathlib.Path(__file__).resolve().parent.parent
PACKAGE = "nz.stone_and_banner.benchmark"
APK = ROOT / "build/app/outputs/flutter-apk/app-arm64-v8a-profile.apk"
SLOW_GAP_MS = 20


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("device")
    parser.add_argument("--no-build", action="store_true")
    parser.add_argument("--keep", action="store_true", help="leave it installed")
    options = parser.parse_args()
    adb = ["adb", "-s", options.device]
    if not options.no_build:
        fixture = (ROOT / "test/fixtures/idle_bot_roll.json").read_bytes()
        subprocess.run(
            ["flutter", "build", "apk", "--profile", "--split-per-abi",
             "--target-platform", "android-arm64",
             "--android-project-arg=benchmarkId=true",
             f"--dart-define=ROLL_REPLAY={base64.b64encode(fixture).decode()}",
             "-t", "tool/profile_dice_roll.dart"],
            cwd=ROOT, check=True)
    subprocess.run([*adb, "install", "-r", str(APK)], check=True)
    trials, complete = [], False
    try:
        subprocess.run([*adb, "logcat", "-c"], check=True)
        subprocess.run([*adb, "shell", "am", "start", "-S", "-n",
                        f"{PACKAGE}/nz.stone_and_banner.MainActivity"], check=True)
        log = subprocess.Popen([*adb, "logcat", "-s", "flutter:I"],
                               stdout=subprocess.PIPE, text=True)
        deadline = threading.Timer(120, log.kill)
        deadline.start()
        for line in log.stdout:
            if "DICE_FAILED" in line:
                print(line.strip())
            if "DICE_TRIAL " in line:
                trials.append(json.loads(line.split("DICE_TRIAL ", 1)[1]))
                print(trials[-1], flush=True)
            if "DICE_COMPLETE" in line:
                complete = True
                break
        deadline.cancel()
        log.kill()
    finally:
        if options.keep:
            subprocess.run([*adb, "shell", "am", "force-stop", PACKAGE])
        else:
            subprocess.run([*adb, "uninstall", PACKAGE])

    original = [t for t in trials if not t["held"]]
    fixed = [t for t in trials if t["held"]]
    if not complete or not original or not fixed:
        print("INCONCLUSIVE: the run did not finish")
        return 2
    for name, group in (("original", original), ("fixed", fixed)):
        print(f"{name}: median worst gap "
              f"{statistics.median(t['worst_gap_ms'] for t in group):.1f} ms, "
              f"median frames {statistics.median(t['frames'] for t in group)}")
    # One stray frame can be the phone's own work; a slow display never is.
    stuttered = [t for t in fixed if t["slow_gaps"] > 1]
    if stuttered:
        print(f"FAIL: {len(stuttered)}/{len(fixed)} fixed rolls stuttered")
        return 1
    if statistics.median(t["worst_gap_ms"] for t in original) <= SLOW_GAP_MS:
        print("INCONCLUSIVE: this display did not slow down while idle")
        return 2
    print("PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
