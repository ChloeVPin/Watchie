"""Run with both menu extras closed. Uses launch-only defaults for Watchie."""
import argparse
import csv
from datetime import datetime
from pathlib import Path
import re
import subprocess as sp
import time

parser = argparse.ArgumentParser()
parser.add_argument("--all-readings", action="store_true", help="Pin all ten Watchie metrics at one second")
options = parser.parse_args()
pinned = "CPU,Memory,Storage,Network,Battery,GPU,Thermal,Temperature,Fans,Disk I/O" if options.all_readings else "CPU"
root = Path(__file__).resolve().parents[1]
apps = [root / "work/Build/Build/Products/Release/Watchie.app", Path("/Applications/Stats.app")]
for app in apps:
    if not app.exists() or sp.run(["pgrep", "-x", app.stem], stdout=sp.DEVNULL).returncode == 0:
        raise SystemExit(f"Build {app.stem} and close any running instance first.")

tasks = []
try:
    for app in apps:
        cmd = [app / "Contents/MacOS" / app.stem]
        if app.stem == "Watchie":
            cmd += ["-rate", "1", "-menuMetrics", pinned, "-hidden", ""]
        tasks.append(sp.Popen(cmd, stdout=sp.DEVNULL, stderr=sp.DEVNULL))
    time.sleep(10)
    with (root / "work/pairs.csv").open("w") as out:
        writer = csv.writer(out)
        writer.writerow(["round", "load", "app", "cpu", "memory_M", "idlew", "power", "timestamp"])
        for index in range(3):
            for load in (["idle", "active"] if index != 1 else ["active", "idle"]):
                print(index, load, flush=True)
                worker = sp.Popen(["yes"], stdout=sp.DEVNULL) if load == "active" else None
                try:
                    args = ["top", "-l", "32", "-s", "1", "-stats", "pid,command,cpu,mem,idlew,power"]
                    for task in tasks:
                        args += ["-pid", str(task.pid)]
                    output = sp.check_output(args, text=True)
                    timestamps = [datetime.strptime(t, "%Y/%m/%d %H:%M:%S").isoformat() for t in
                                  re.findall(r"^\d{4}/\d\d/\d\d \d\d:\d\d:\d\d", output, re.M)]
                    if len(timestamps) != 32:
                        raise RuntimeError("Incomplete top timestamps")
                    for task in tasks:
                        rows = [line.split() for line in output.splitlines() if line.strip().startswith(str(task.pid)+" ")]
                        if len(rows) != 32:
                            raise RuntimeError(f"Incomplete samples for {task.pid}")
                        for timestamp, (_, name, cpu, mem, wake, power) in zip(timestamps[2:], rows[2:]):
                            size, unit = re.fullmatch(r"([0-9.]+)([KMG])[+-]?", mem).groups()
                            writer.writerow([index, load, name, cpu, float(size)*{"K":1/1024,"M":1,"G":1024}[unit], wake.strip("+-"), power.strip("+-"), timestamp])
                    out.flush()
                finally:
                    if worker:
                        worker.terminate()
                        worker.wait()
finally:
    for task in tasks:
        if task.poll() is None:
            task.terminate()
            task.wait(timeout=10)
