<img src="Design/Watchie-Liquid-Glass.png" alt="Watchie" width="64">

# Watchie

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/dark.png">
  <img align="right" width="320" src="docs/overview.png" alt="CPU and memory graphs above eight system readings">
</picture>

Track CPU, memory and disk activity in your Mac’s menu bar.

### Run

On macOS 27 or later, open `Watchie.xcodeproj` in Xcode 27.3 and press **⌘R**.

Click **CPU** to see the busiest processes, or pin live readings in **Settings → Menu Bar**.

### Performance

Watchie averaged [0.43% idle CPU](docs/Performance.md) on an M2 MacBook Air with all ten readings updating every second.

[Build and test](docs/Build.md) · [Alerts and Keep Awake](docs/Build.md#controls) · [MIT License](LICENSE)
