# Watchie and Stats 3.1.4

## Ten readings at one second

The optimized release averaged 0.43% idle CPU on an M2 MacBook Air with 8 GB, macOS 27.4 and AC power. Both Watchie builds pinned all ten readings. Stats used its seven enabled monitoring modules. The Stats rows below are from the optimized run.

| Closed panels | Mean CPU | Mean MEM | Idle wakes/s | POWER |
| --- | ---: | ---: | ---: | ---: |
| Watchie before | 1.70% | 18.4 M | 0.41 | 1.71 |
| Watchie after | 0.43% | 19.0 M | 0.11 | 0.43 |
| Stats | 3.33% | 39.2 M | 0.30 | 3.35 |
| Watchie after, busy core | 0.12% | 19.0 M | 0.00 | 0.12 |
| Stats, busy core | 1.48% | 39.3 M | 0.00 | 1.48 |

[Paired samples](ten-readings.csv) cover both builds. Each pair ran three rounds of 30 retained observations per workload after dropping the first two per interval. Wake rates use actual top timestamps. POWER is a relative score. Idle means no generated CPU worker. The busy run used one yes process. A separate Watchie session with Keep Awake remained open and was excluded from both pairs.

The Disk and Sensors modules in Stats cover several Watchie readings. Stats checks a broader sensor set and uses a five-second battery interval. Watchie reads temperature and thermal pressure separately. This Mac has no fan. Neither app had its panel open during sampling.

Cached launch medians were 669 ms for Watchie and 2253 ms for Stats across four alternating launches each. These measure launch completion with the existing Watchie session still running.

A separate optimized harness alternated CPU detail and settings for 20 open and close cycles. Five seconds after the final cycle, the previous build held 46 MiB. The new build held 41 and 40 MiB across two runs. All popovers and hosting controllers were released at each check. This measures short-term retention only. The last run verified all ten metrics were requested every 1.008 seconds on average with Low Power Mode off.

First [build Watchie in Release mode](Build.md) and install Stats in `/Applications`. Enable CPU, RAM, Disk, Network, Battery, GPU and Sensors in Stats with their default refresh intervals. Quit both apps before running the benchmark and summary below. Use the retention test separately.

```sh
python3 Tests/Benchmark.py --all-readings
```

```sh
python3 Tests/Summary.py
```

```sh
bash Tests/retention.sh
```

## Earlier seven-metric baseline

The comparison uses an Apple M2 with 8 GB on AC power, macOS 27.4 and a Swift 6 release build compiled with Xcode 27.3. Results apply to this Mac and these configurations.

### Closed panels

| Workload | App | Mean CPU | Median CPU | Mean MEM | Idle wakeups/s | POWER |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Idle | Watchie | 0.76% | 0.8% | 18.0 M | 0.41 | 0.78 |
| Idle | Stats | 3.40% | 3.5% | 61.2 M | 0.17 | 3.41 |
| One busy core | Watchie | 0.28% | 0.3% | 18.0 M | 0.00 | 0.28 |
| One busy core | Stats | 3.22% | 1.6% | 63.2 M | 0.00 | 3.22 |

Watchie met the initial idle budgets of under 1% CPU and 30 M memory on this machine. It caused more idle wakeups. The difference was about one extra wakeup every four seconds. The default icon-only mode uses a slower cadence than this test.

Stats rose from 39 M in the first idle interval to about 72 M later in the run. Its 39% CPU peak under load affected the mean. A preliminary run during development measured 39 M and 1.44% mean CPU under load for Stats, with Watchie at 18 M and 0.25%. The reason for the variance is unknown. The preliminary run overlapped other work and is excluded from this table. [Final samples](measurements.csv) include all 360 retained observations.


Both apps ran simultaneously. Each round included one interval without a generated workload and one with a single CPU-bound yes process writing to /dev/null. The middle round reversed the order. Idle means no benchmark worker. The desktop and system services remained active. No build or profiler ran during the final pairs.

Watchie monitored all seven metrics with CPU in the menu bar at one second. It refreshed the other six roughly every ten seconds while closed. Stats retained its enabled CPU, RAM, disk, network, battery, GPU and Sensors modules. No per-module interval overrides were present. The [Stats reader](https://github.com/exelban/stats/blob/v3.1.4/Kit/module/reader.swift) defaults to one second and the [battery reader](https://github.com/exelban/stats/blob/v3.1.4/Modules/Battery/readers.swift) defaults to five. Individual subreaders have their own schedules. Watchie uses system thermal pressure and omits raw sensor polling. This compares the cost of the two configurations. It cannot isolate implementation efficiency at equal sensor coverage.

Each app had ten seconds to start. Each of six runs used 32 one-second top samples, dropping the first two. CPU is percent of one logical core. MEM is the process footprint reported by top. IDLEW is cumulative, so each rate uses the difference across 29 nominal intervals. POWER is Apple's relative score, not watts. A busy CPU may have no idle wakeups. Only the two main processes were sampled. Separate background services are excluded.

### Launch and interaction

Four launches per app alternated order through NSWorkspace. Timing stopped when macOS reported isFinishedLaunching, with 5 ms polling. These were cached local launches, with no reboot or cache flush.

| App | First observed | Next three | Median of all four |
| --- | ---: | ---: | ---: |
| Watchie | 666 ms | 190, 150, 216 ms | 203 ms |
| Stats | 2,077 ms | 1,856, 1,826, 1,746 ms | 1,841 ms |

The optimized Watchie harness measured 225 ms from the first toggle through displayIfNeeded. Five repeated opens of the fixture harness took 24–29 ms after rounding. This measures application-side presentation only. Stats popover latency was not instrumented.

With the CPU panel open at one second, the optimized harness measured 1.66% CPU, 38.5 M memory, 0.29 idle wakeups/s and 1.67 POWER across 15 samples after discarding the first. It rendered the history and ranked processes. This test used a separate executable with the same model, collector and views. The other app was closed.

### Instruments

A separate 12-second Time Profiler capture attached to the release process with the one-second CPU label. Of 140 stack samples, 123 contained AppKit, 18 contained Delegate.updateLabel and four contained Collector.sample. Counts overlap. A stack sample includes callers, so it does not measure exclusive time or attribute idle wakeups.

### Original commands

These commands now run the current release. Build the Release scheme first. Quit both apps before the paired and launch tests. The scripts launch temporary instances and close only those instances. The paired test uses temporary Watchie launch arguments and retains Stats preferences. Keep the menu panels closed and the power source constant.

```sh
python3 Tests/Benchmark.py
```

```sh
python3 Tests/Summary.py
```

```sh
swiftc -parse-as-library -O Tests/Launch.swift -o work/launch
```

```sh
work/launch
```

```sh
bash Tests/profile.sh
```
