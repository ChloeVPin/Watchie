# Build and validation

Watchie targets macOS 14 Sonoma or later on Apple silicon and Intel. It uses Swift 6 and Apple frameworks. The release was built with Xcode 27.3 and the macOS 27.3 SDK.

Open `Watchie.xcodeproj` in Xcode and press Command-R, or build both architectures from the project root.

```sh
xcodebuild -project Watchie.xcodeproj -scheme Watchie -derivedDataPath work/Build -configuration Release -destination 'generic/platform=macOS' ONLY_ACTIVE_ARCH=NO ARCHS='arm64 x86_64' build
```

```sh
open work/Build/Build/Products/Release/Watchie.app
```

The release uses ad hoc signing with the hardened runtime enabled. It has no Developer ID signature or Apple notarization. Gatekeeper may block downloads. Respect system warnings or build from source. Login registration uses SMAppService and can require system approval.

To make the DMG and its checksum in `work`, run the script below. It stops if the app carries the debugging entitlement, lacks the hardened runtime or is not universal.

```sh
bash Scripts/dmg.sh
```

The [release](https://github.com/ChloeVPin/Watchie/releases/latest) includes a SHA-256 checksum. With both files in the same directory, check the download with the following command.

```sh
shasum -a 256 -c Watchie.dmg.sha256
```

The v0.1.0 DMG was mounted read-only and the copied app launched in both native ARM64 and translated x86_64 modes on an M2. The forced Rosetta run reported lower memory usage and only a battery temperature. Use the native slice on Apple silicon. Physical Intel Macs and macOS 14 were not available for testing.

## Data

Collector runs in an actor. Monitor owns a single cancellable sampling loop. Panel renders up to 60 samples per metric. Only preferences persist. Version 0.1.1 changed the bundle ID from `local.watchie.monitor` to `com.chloe.watchie`. The first launch copies the old settings, moves the login item and, if alerts were set, asks for notification permission again. The default two-second interval becomes ten seconds when closed in icon mode without alerts. With menu values or authorized alerts, all selected metrics keep their selected interval while the other metrics update roughly every ten seconds. The popover releases its SwiftUI host when closed. Low Power Mode sets a five-second floor. Process rankings run only in CPU or memory detail. Sleep clears history and wake resets counters. While the display is off, only metrics with an alert are sampled.

| Reading | Source and limits |
| --- | --- |
| CPU | Mach host tick deltas across cores. The first reading needs two samples. |
| Memory | Active, wired and compressed pages from Mach VM statistics. An estimate that can differ from Activity Monitor. |
| Processes | libproc task times and resident bytes. macOS refuses system processes, so they are not listed. Resident pages can be shared. |
| Storage | Data volume capacity and free bytes, including the effects of snapshots. |
| Network | Running en interfaces via the Darwin NET_RT_IFLIST2 routing table. Read 64-bit counters and restart the baseline after interface changes or counter resets. |
| Battery | IOKit internal power source. Desktops may have none. |
| GPU | Optional IOAccelerator registry counter. The driver key is undocumented and may disappear. |
| Thermal | ProcessInfo thermal pressure. |
| [Temperature](temperature.png) | Highest readable CPU, GPU or battery sensor, from a key list for each chip (M1 to M6 and Intel). Without a CPU sensor it shows a dash and the reason. Detail lists each component’s peak in °C. Only the M2 list was checked on a real Mac. The others were tested with fixtures. |
| Fans | Read-only RPM per fan. A stopped fan can report zero. Known fanless models show Fanless Mac. |
| [Disk I/O](io.png) | IOBlockStorageDriver byte deltas across physical drives per second. Menu shows both directions. Chart and alerts use their sum. Resets the baseline after drive changes. |

Temperature and fan readings use undocumented, read-only AppleSMC keys through IOKit. Keys vary by model and OS. Missing probes stay unavailable. Watchie never writes to the controller.

## Controls

[Alerts](alerts.png) asks for permission only on request. Enable a threshold for a visible metric. Two consecutive samples must meet the limit, at or below for battery and at or above for other readings. Another alert requires recovery and five minutes. Hiding the metric removes its threshold. Focus and notification settings affect delivery. On this Mac, macOS granted permission and logged banner presentation for one local test notification.

[Keep Awake](awake.png) uses an IOKit idle sleep assertion with optional display protection. Use the cup to start or stop it. The assertion ends at the deadline, on stop or on exit. Sessions do not restart at launch. Manual sleep and closing the lid still work.

Watchie runs locally without an account, telemetry or a privileged helper. Screenshots use sample data.

## Menu readings

Open Settings → Menu Bar to pin readings to one menu item. The first selection appears closest to the logo. Turn a reading off and back on to move it to the end. Choosing a disabled metric enables it in the overview too. Hiding it in Overview removes it from the menu. Icon only clears all pins. Existing single selections migrate automatically.

One reading keeps the compact value-only presentation. Two or three include short labels. Four through ten use two lines. The tooltip and accessibility label use full names. Missing or stale samples display a dash. If space is tight, choose fewer readings.

[Menu settings](menu.png) · [Three readings](three-strip.png) · [Ten readings](ten-strip.png) · [Dark menu](ten-dark.png)

## Validation

Apple M2, 8 GB, macOS 27.4, Xcode and macOS SDK 27.3. Build with Swift 6. Run the checks from the project root.

```sh
bash Tests/run.sh
```

The checks cover all 1,024 menu selection subsets, single-value migration, persisted order, accessibility labels, all 90 ordered featured pairs, swaps, hidden selections and persistence. They use live collectors and fixed inputs for counter resets, interface changes, invalid values, time changes, history bounds and old settings names. A separate AppKit harness opens and closes the status item, checks its accessibility label, exercises sleep and wake callbacks and renders synthetic data. The M2 MacBook Air returned CPU, GPU and battery temperatures. A temporary 16 MiB uncached file test showed physical reads and writes. The fanless Mac returned no RPM. Fixtures cover fan decoding, alert direction, recovery and cooldown. A local pmset check verified system and display assertions, manual stop and short expiry. The 24-hour mode was started and stopped early. No automated test changes login registration or sleeps the Mac.

| View | Original | Current |
| --- | --- | --- |
| Overview | [Light](before/overview.png) | [Light](overview.png) · [Dark](dark.png) |
| CPU | [History](before/cpu.png) | [Interactive chart](cpu.png) |
| Settings | [Original controls](before/settings.png) | [Overview](settings.png) · [General](general.png) |

[Overview](pending-overview.png) and [CPU detail](pending-cpu.png) use static placeholders until samples arrive. Permission errors and unavailable hardware keep their own explanations.

The status item and transient popover use AppKit. SwiftUI provides native forms, toggles, pickers, buttons, semantic colors and SF Symbols. Settings → Overview lets you choose the left and right featured metrics. CPU and Memory are the defaults. Choosing the metric on the other side swaps their positions. Choosing a hidden metric enables it. Hiding one expands the other, and showing it restores its saved position. Restore defaults brings back CPU and Memory without resetting other settings. [Example with Network and Battery](featured.png). Storage and battery use capacity bars, while network and GPU show compact histories. Settings includes a live transparency slider above the grouped form. At 0% the panel is opaque. At 100% the native macOS popover material shows through. Reduce Transparency or Increase Contrast forces an opaque panel and preserves the saved value. The overview draws small traces in Canvas. Swift Charts provides selectable detail history and axis labels. Text exposes current values, peaks and trends without relying on color. The panel sizes itself to the selection. Escape goes back one level or closes the overview. From the overview, Command-1 through Command-7 open CPU, memory, storage, network, battery, GPU and thermal detail respectively when visible. Command-8, Command-9 and Command-0 open temperatures, fans and disk I/O. The panel declares Command-comma for settings, Command-[ to return and Command-Q to quit while the panel has focus.

## Icon

The [1024 × 1024 Liquid Glass PNG](../Design/Watchie-Liquid-Glass.png) is the original default export. Edit the layered source in `Design/Watchie.icon` with Icon Composer. The Xcode resources phase passes it to the asset compiler under the name Watchie. The bundle declares Watchie in both icon keys. Assets.car contains 2× representations from 16 through 512 points, plus layered artwork. The fallback ICNS contains 16 and 128 point images at both scales. The menu bar and overview use Design/Watchie Signal Outline.svg as a template image. The app has no persistent Dock tile because LSUIElement is enabled.

After building, run the icon check from the project root.

```sh
swift Tests/Icon.swift
```

The test resolved the app icon via NSWorkspace at 16, 32, 64, 128, 256 and 512 points at both 1× and 2×. All 24 rasterizations retained horizontal padding. Aqua and Dark Aqua returned the same light artwork on this Mac, so the test does not establish a distinct dark, clear or tinted result.

## Coverage limits

The panel adapts its height to the selected content, with a fixed width of 406 points. Xcode extracts localizable strings and numbers use locale-aware formatters. Only English is delivered. The harness checks the status item accessibility label. Keyboard shortcuts are declared in SwiftUI. Full VoiceOver navigation, alternate locales, login approval, hardware sleep, multi-display placement, physical Retina displays, Finder and Dock appearance comparisons, Intel systems and Macs without batteries still need manual checks. Live fan RPM still needs verification on a Mac with fans.

[Performance measurements](Performance.md) · [Scope decisions](Flows.md)
