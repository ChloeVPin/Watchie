<img src="Design/Watchie-Liquid-Glass.png" alt="Watchie" width="64">

# Watchie

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/dark.png">
  <img align="right" width="320" src="docs/overview.png" alt="CPU and memory graphs above eight system readings">
</picture>

Track CPU, memory and disk activity in your Mac’s menu bar.

### Download

**[Download Watchie for Mac](https://github.com/ChloeVPin/Watchie/releases/latest/download/Watchie.dmg)** · [Release notes](https://github.com/ChloeVPin/Watchie/releases/latest)

One DMG for Apple silicon and Intel Macs running macOS 14 or later. Open the DMG, drag Watchie into Applications, then open it from there.

**macOS can’t verify Watchie** on first launch, because the app is ad hoc signed and hasn’t been notarized by Apple. If you trust the download:

1. Open Watchie once and close the warning with **Done**.
2. Go to **System Settings → Privacy & Security**, scroll to **Security** and click **Open Anyway** next to Watchie.
3. When the warning comes back, click **Open**.

If macOS says the app is damaged or will harm your Mac, stop and [check Apple’s guidance](https://support.apple.com/en-us/102445).

Click **CPU** to see the busiest of your own processes, or pin live readings in **Settings → Menu Bar**. macOS doesn’t let Watchie read system processes.

### Performance

Watchie averaged [0.43% idle CPU](docs/Performance.md) on an M2 MacBook Air with all ten readings updating every second.

[Build and test](docs/Build.md) · [Alerts and Keep Awake](docs/Build.md#controls) · [MIT License](LICENSE)
