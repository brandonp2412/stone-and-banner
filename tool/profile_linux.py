#!/usr/bin/env python3
"""Native profile-mode capture. Output is private, outside the repository."""
import argparse
import json
import os
from pathlib import Path
import re
import signal
import subprocess
import time
import urllib.parse
import urllib.request


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    parser.add_argument("--target", default="")
    parser.add_argument("--port", type=int, default=19431)
    args = parser.parse_args()
    out = args.output.resolve()
    out.mkdir(parents=True, exist_ok=False)
    for name in ("config", "data", "acks"):
        (out / name).mkdir()
    env = dict(os.environ, DWL_APP_ID=os.environ.get("DWL_APP_ID") or "hidden",
               STONE_PROFILE_HIDDEN="1",
               XDG_CONFIG_HOME=str(out / "config"),
               XDG_DATA_HOME=str(out / "data"))
    cmd = ["flutter", "run", "-d", "linux", "--profile", "-t",
           "tool/profile_all_animations.dart",
           f"--vm-service-port={args.port}",
           f"--dart-define=AUDIT_TARGET={args.target}",
           f"--dart-define=AUDIT_CAPTURE_DIR={out / 'acks'}"]
    root = Path(__file__).resolve().parents[1]

    def rpc(url, method, **params):
        with urllib.request.urlopen(
            url + method + "?" + urllib.parse.urlencode(params), timeout=10
        ) as response:
            data = json.load(response)
        if "error" in data:
            raise RuntimeError(data["error"])
        return data.get("result", data)

    with (out / "run.log").open("w") as log:
        proc = subprocess.Popen(cmd, cwd=root, env=env, stdin=subprocess.PIPE,
                                stdout=log, stderr=subprocess.STDOUT,
                                start_new_session=True)
        url = None
        seen = set()
        try:
            deadline = time.monotonic() + 1200
            while time.monotonic() < deadline:
                content = (out / "run.log").read_text()
                match = re.search(r"http://127\.0\.0\.1:" + str(args.port)
                                  + r"/[^\s]+", content)
                if match and url is None:
                    url = match.group()
                    flags = rpc(url, "getVMTimelineFlags")
                    (out / "timeline-flags.json").write_text(json.dumps(flags))
                    vm = rpc(url, "getVM")
                    isolates = vm.get("isolates", [])
                    main_isolate = next(
                        (i["id"] for i in isolates if i.get("name") == "main"),
                        isolates[0]["id"] if isolates else None,
                    )
                for line in content.splitlines():
                    if not url or not line.startswith("AUDIT {"):
                        continue
                    trial = json.loads(line[6:])
                    if trial["frames"] == 0:
                        raise RuntimeError(f"No rendered frames: {trial['name']}")
                    start = trial["startUs"]
                    if start in seen:
                        continue
                    end = trial["endUs"]
                    stem = out / f"{len(seen) + 1:03d}"
                    trace = rpc(url, "getVMTimeline", timeOriginMicros=start,
                                timeExtentMicros=end - start)
                    stem.with_suffix(".timeline.json").write_text(json.dumps(trace))
                    markers = [e for e in trace["traceEvents"]
                               if e.get("name") == "AUDIT_START"
                               and e.get("ts") == start]
                    # Timeline.now and marker timestamp may differ by a few us.
                    if not markers:
                        markers = [e for e in trace["traceEvents"]
                                   if e.get("name") == "AUDIT_START"]
                    if markers:
                        isolate = markers[0].get("args", {}).get("isolateId")
                    else:
                        isolate = main_isolate
                    if isolate:
                        try:
                            cpu = rpc(url, "getCpuSamples", isolateId=isolate,
                                      timeOriginMicros=start,
                                      timeExtentMicros=end - start)
                            stem.with_suffix(".cpu.json").write_text(json.dumps(cpu))
                        except Exception as error:
                            print("CPU capture unavailable:", error, flush=True)
                    stem.with_suffix(".metrics.json").write_text(json.dumps(trial))
                    print(json.dumps(trial), flush=True)
                    seen.add(start)
                    (out / "acks" / f"{start}.ack").touch()
                if "AUDIT_COMPLETE" in content:
                    return
                if proc.poll() is not None:
                    raise RuntimeError(f"Flutter exited: {proc.returncode}")
                time.sleep(.1)
            raise TimeoutError("Profiling did not finish")
        finally:
            if proc.poll() is None:
                os.killpg(proc.pid, signal.SIGTERM)
                proc.wait(timeout=15)


if __name__ == "__main__":
    main()
