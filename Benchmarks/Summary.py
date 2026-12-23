"""Summarize top samples, treating IDLEW as a cumulative process counter."""
import csv
from collections import defaultdict
from datetime import datetime
from pathlib import Path
from statistics import mean, median

samples = defaultdict(list)
times = defaultdict(list)
path = Path(__file__).resolve().parents[1] / "work/pairs.csv"
with path.open() as stream:
    for row in csv.DictReader(stream):
        key = (row["load"], row["app"], row["round"])
        if row.get("timestamp"):
            times[key].append(datetime.fromisoformat(row["timestamp"]))
        samples[key].append([float(row[name].strip("+-")) for name in
                             ("cpu", "memory_M", "idlew", "power")])

averages = defaultdict(list)
print("load app round CPU% MEM(M) idle_wakes/s POWER")
for key, rows in sorted(samples.items()):
    assert len(rows) == 30
    cpu, mem, wake, power = zip(*rows)
    assert all(b >= a for a, b in zip(wake, wake[1:]))
    elapsed = (times[key][-1] - times[key][0]).total_seconds() if times[key] else len(wake)-1
    values = mean(cpu), mean(mem), (wake[-1]-wake[0])/elapsed, mean(power)
    print(*key, *(round(n, 3) for n in values))
    averages[key[:2]].append(values)
for key, runs in averages.items():
    print(*key, "mean", *(round(mean(v), 3) for v in zip(*runs)))
for key in sorted(averages):
    rows = [sample for group, block in samples.items() if group[:2] == key for sample in block]
    print(*key, "median CPU, peak CPU, median MEM", median(x[0] for x in rows),
          max(x[0] for x in rows), median(x[1] for x in rows))
