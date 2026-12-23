<img src="Design/icon.png" alt="Watchie" width="64">

# Watchie

CPU, memory, temperature and more, one click away in your Mac’s menu bar.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/panel-dark.webp">
  <img src="docs/panel-light.webp" alt="Watchie’s panel: a CPU card and a memory card, then a quiet row each for storage, network, battery, GPU, temperature, fans and disk" width="404">
</picture>

## Download

**[Download Watchie for Mac](https://github.com/ChloeVPin/Watchie/releases/latest/download/Watchie.dmg)**, then drag it into Applications. One file for Apple silicon and Intel, macOS 14 or later.

Watchie isn’t notarized by Apple, so macOS stops the first open. If you trust the download:

1. Open Watchie once and close the warning with **Done**.
2. In **System Settings → Privacy & Security**, click **Open Anyway** next to Watchie.
3. When the warning comes back, click **Open**.

If macOS says the app is damaged or will harm your Mac, stop and [check Apple’s guidance](https://support.apple.com/en-us/102445).

## Use

- **Click a reading** for its history. CPU and Memory also list your busiest processes.
- **Pin readings** to the menu bar in Settings.
- **Set an alert**, and a reading past your limit turns orange.
- **Click the cup** to keep your Mac awake.

Everything stays on your Mac. With all ten readings updating every second, Watchie used [0.43% of one CPU core](docs/Performance.md) on an M2 MacBook Air.

[Guide](docs/Guide.md) · [Build and test](docs/Build.md) · [MIT License](LICENSE)
