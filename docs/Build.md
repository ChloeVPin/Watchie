# Build and test

Needs Xcode 27. Open `Watchie.xcodeproj` and press Command-R, or build from the project’s folder:

```sh
xcodebuild -project Watchie.xcodeproj -scheme Watchie -derivedDataPath work/Build -configuration Release -destination 'generic/platform=macOS' ONLY_ACTIVE_ARCH=NO ARCHS='arm64 x86_64' build
open work/Build/Build/Products/Release/Watchie.app
```

`bash Scripts/dmg.sh` makes the disk image and its checksum in `work`. It stops if the app can be debugged, lacks the hardened runtime or isn’t universal.

## Test

```sh
bash Tests/run.sh
```

This checks the readings against made-up and live data, then opens the real panel with sample data and draws every screen into `work`. Set `SHOTS=1` when running `work/render` to take the pictures for these docs, which needs Screen Recording. After a build, `swift Tests/Icon.swift` checks the icon.

Tested on an M2 MacBook Air with macOS 27.4. Not tested on a real Intel Mac, a Mac with fans, or macOS 14.

## Layout

- `Sources/Collector.swift` and `Hardware.swift` read the system. `Metrics.swift` holds the readings.
- `Sources/Watchie.swift` runs the sampling loop and the menu bar item. `Panel.swift` and `Controls.swift` draw the panel.
- `Benchmarks` has the scripts behind [Performance](Performance.md).

One loop does all the sampling. It slows to ten seconds when the panel is closed and nothing is pinned, pauses while the display is off unless an alert needs it, and starts fresh after sleep.

## Where readings come from

| Reading | Source and limits |
| --- | --- |
| CPU | Mach tick counts across all cores. Needs two samples. |
| Memory | Active, wired and compressed pages. An estimate that can differ from Activity Monitor. |
| Processes | `libproc`. macOS refuses system processes, so they aren’t listed. |
| Storage | Used space on the data volume. Snapshots can affect it. |
| Network | 64-bit counters of the running `en` interfaces, local traffic included. |
| Battery | IOKit’s internal power source. |
| GPU | An undocumented counter of the graphics driver. Some Macs don’t have it. |
| Thermal | macOS’s own thermal pressure level. |
| Temperature | The warmest readable CPU, GPU or battery sensor, from a key list for each chip (M1 to M6 and Intel). Only the M2 list was checked on a real Mac. Without a CPU sensor there is no overall value. |
| Fans | Speed of each fan. Never changed. |
| Disk I/O | Reads and writes of the physical drives. |

Temperature and fans come from undocumented, read-only SMC keys. A missing sensor shows a dash and the reason, never zero.

## Icon

Edit `Design/Watchie.icon` with Icon Composer. The menu bar uses `Design/Watchie Signal Outline.svg`.
