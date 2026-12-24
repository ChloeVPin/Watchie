import SwiftUI

struct Fixture: Sampling {
  func reset() async {}
  func sample(_ metrics: [Metric], detail: Metric?) async -> Sample {
    var sample = Sample(detail: detail)
    for (m, v) in zip(Metric.allCases, [27.0, 63, 54, 1_420_000, 81, 12, 0, 45, 2100, 8_000_000]) {
      sample.readings[m] = Reading(
        v,
        [
          "8 logical cores", "10.1 GB of 16 GB", "235 GB free of 512 GB", "↓ 1.2 MB/s   ↑ 220 KB/s",
          "On battery", "Device utilization", "System pressure", "CPU", "Fan 1",
          "R 6 MB/s   W 2 MB/s",
        ][Metric.allCases.firstIndex(of: m)!])
    }
    sample.readings[.io] = Reading(
      8_000_000, "R 6 MB/s   W 2 MB/s",
      breakdown: [
        SensorValue(name: "Read", value: 6_000_000), SensorValue(name: "Write", value: 2_000_000),
      ])
    sample.readings[.temperature] = Reading(
      45, "CPU · highest",
      breakdown: [
        SensorValue(name: "CPU", value: 45), SensorValue(name: "GPU", value: 39),
        SensorValue(name: "Battery", value: 25),
      ])
    sample.processes = (1...5).map {
      ProcessRow(pid: Int32($0), name: "Example \($0)", value: Double(50 / $0))
    }
    sample.restricted = true
    return sample
  }
}
actor Recorder: Sampling {
  private(set) var requests: [[Metric]] = []
  func clear() { requests = [] }
  func reset() async {}
  func sample(_ metrics: [Metric], detail: Metric?) async -> Sample {
    requests.append(metrics)
    return await Fixture().sample(metrics, detail: detail)
  }
}
@main struct Render {
  @MainActor static func main() {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    Task { @MainActor in
      do { try await exercise() } catch { fatalError(String(describing: error)) }
      exit(0)
    }
    app.run()
  }
  @MainActor static func exercise() async throws {
    for metric in Metric.allCases {
      for n in [0.0, 1, 2, 25, 50, 75, 100] {
        let name = metric.icon(for: n)
        precondition(NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil, name)
      }
      precondition(
        NSImage(systemSymbolName: metric.symbol, accessibilityDescription: nil) != nil,
        metric.rawValue)
    }
    var gate = AlertGate()
    let startTime = Date()
    for (i, value) in [90.0, nil, 90, 91, 92, 80, 90, 90, 90, 90].enumerated() {
      let fired = gate.trigger(
        value, limit: 90, low: false, now: startTime.addingTimeInterval(i >= 8 ? 310 : Double(i)))
      precondition(fired == (i == 3 || i == 8))
    }
    var low = AlertGate()
    precondition(!low.trigger(20, limit: 20, low: true, now: startTime))
    precondition(low.trigger(19, limit: 20, low: true, now: startTime))
    let model = Monitor(source: Fixture())
    model.alerts.configure(.io, limit: 100)
    precondition(Alerts().limits[Metric.io.rawValue] == 100)
    let busy = Sample(readings: [.io: Reading(100_000_000)])
    precondition(!model.alerts.shouldNotify(.io, sample: busy))
    model.alerts.authorization = .authorized
    precondition(
      !model.alerts.shouldNotify(.io, sample: Sample(readings: [.io: Reading(99_999_999)])))
    precondition(!model.alerts.shouldNotify(.io, sample: busy))
    model.alerts.reset()
    precondition(!model.alerts.shouldNotify(.io, sample: busy))
    precondition(model.alerts.shouldNotify(.io, sample: busy))
    precondition(!model.alerts.shouldNotify(.io, sample: busy))
    model.alerts.authorization = .notDetermined
    model.alerts.configure(.io, limit: nil)
    let session = model.awake
    session.start(seconds: 86400, display: false)
    precondition(session.active && (session.end?.timeIntervalSinceNow ?? 0) > 86390)
    for minutes in [15, 60, 240, 480] {
      let seconds = Double(minutes) * 60
      session.start(seconds: seconds)
      precondition(
        session.active && session.display && (session.end?.timeIntervalSinceNow ?? 0) > seconds - 1)
    }
    session.start(seconds: 0.1, display: false)
    session.start()
    try await Task.sleep(for: .milliseconds(250))
    session.checkTime()
    precondition(session.active && session.display && session.end == nil)
    session.release()
    let relaunched = AwakeSession()
    relaunched.resume()
    precondition(relaunched.active && relaunched.display && relaunched.end == nil)
    relaunched.stop()
    session.resume()
    precondition(!session.active)
    session.start(seconds: nil, display: false)
    session.release()
    session.resume()
    precondition(session.active && !session.display && session.end == nil)
    session.start(seconds: 2)
    relaunched.resume()
    precondition(!relaunched.active)
    precondition(session.active && session.display)
    try await Task.sleep(for: .milliseconds(2300))
    precondition(!session.active)
    print("Alert and power checks passed")
    try await darkDisplay()
    try await processRows()
    let app = URL(filePath: "/Applications/Watchie.app", directoryHint: .isDirectory)
    let other = URL(filePath: "/Applications/Other.app")
    precondition(LoginItem.isOurs(URL(filePath: "/Applications/Watchie.app"), app: app, id: nil))
    precondition(LoginItem.isOurs(other, app: app, id: "local.watchie.monitor"))
    precondition(!LoginItem.isOurs(other, app: app, id: "com.example.other"))
    model.hidden = ""
    model.restoreFeatured()
    model.feature(.network, on: .left)
    model.feature(.battery, on: .right)
    let restored = Monitor(source: Fixture())
    precondition(restored.topMetrics == [.network, .battery])
    precondition(restored.rows == [.cpu, .memory, .disk, .gpu, .thermal, .temperature, .fans, .io])
    // Thermal joins Temperature once both have a reading, unless it has a card of its own.
    restored.latest = await Fixture().sample(Metric.allCases, detail: nil)
    precondition(restored.rows == [.cpu, .memory, .disk, .gpu, .temperature, .fans, .io])
    precondition(restored.note(.temperature) == "CPU · highest · Nominal")
    restored.latest.readings[.temperature] = Reading(nil, "No CPU sensor")
    precondition(restored.rows.contains(.thermal))
    // Hardware this Mac does not have takes no row, and only a pinned reading stays in Settings.
    restored.latest.readings[.fans] = Reading(nil, "Fanless Mac", absent: true)
    precondition(!restored.rows.contains(.fans) && !restored.available.contains(.fans))
    restored.pin(.fans, enabled: true)
    precondition(!restored.rows.contains(.fans) && restored.available.contains(.fans))
    restored.pin(.fans, enabled: false)
    restored.alerts.configure(.temperature, limit: 45)
    restored.alerts.configure(.battery, limit: 81)
    restored.latest.readings[.temperature] = Reading(45)
    precondition(restored.isPastLimit(.temperature) && restored.isPastLimit(.battery))
    restored.latest.readings[.temperature] = Reading(44)
    restored.latest.readings[.battery] = Reading(82)
    precondition(!restored.isPastLimit(.temperature) && !restored.isPastLimit(.battery))
    restored.alerts.configure(.temperature, limit: nil)
    restored.alerts.configure(.battery, limit: nil)
    restored.pause()
    model.feature(.network, on: .right)
    precondition(model.topMetrics == [.battery, .network])
    model.selection = .network
    model.clearMenu()
    model.pin(.network, enabled: true)
    model.setVisible(.network, false)
    precondition(
      model.selection == nil && model.menuMetrics.isEmpty && model.topMetrics == [.battery])
    model.feature(.network, on: .right)
    precondition(model.topMetrics == [.battery, .network])
    for metric in Metric.allCases { model.setVisible(metric, false) }
    precondition(model.metrics.count == 1)
    model.restoreFeatured()
    precondition(model.topMetrics == [.cpu, .memory])
    model.hidden = ""
    let saved = model.transparency
    model.transparency = 0.37
    precondition(Monitor(source: Fixture()).transparency == 0.37)
    model.transparency = saved
    let delegate = Delegate(monitor: model)
    delegate.applicationDidFinishLaunching(
      Notification(name: NSApplication.didFinishLaunchingNotification))
    guard let button = delegate.item.button else { fatalError("Missing status button") }
    try await Task.sleep(for: .milliseconds(450))
    precondition(button.image?.isTemplate == true && button.image?.size.width == 22)
    precondition(WatchieMark.menuImage !== WatchieMark.image)
    model.clearMenu()
    for m in Metric.allCases {
      model.pin(m, enabled: true)
      model.pin(m, enabled: true)
      precondition(
        button.image?.isTemplate == true
          && (model.menuMetrics.count > 3
            ? button.subviews.contains(where: { $0.frame.width > 40 && $0.hitTest(.zero) == nil })
            : !button.title.isEmpty)
      )
      precondition(button.accessibilityLabel()?.contains(m.rawValue) == true)
    }
    precondition(model.menuMetrics == Metric.allCases)
    precondition(Monitor(source: Fixture()).menuMetrics == Metric.allCases)
    try await Task.sleep(for: .milliseconds(300))
    guard
      let overlay = button.subviews.first(where: {
        $0.frame.width > 40 && $0.hitTest(.zero) == nil && $0.layer?.contents != nil
      })
    else { fatalError("Missing compact readings") }
    precondition(overlay.frame.maxX <= button.bounds.maxX)
    precondition(
      button.subviews.compactMap { $0 as? NSImageView }.contains {
        $0.image === WatchieMark.menuImage && $0.frame.maxX <= overlay.frame.minX
      })
    let firstBitmap = overlay.layer?.contents as AnyObject?
    model.latest.readings[.cpu] = Reading(99)
    delegate.updateLabel()
    precondition(firstBitmap !== overlay.layer?.contents as AnyObject?)
    model.latest.readings[.cpu] = Reading(27)
    delegate.updateLabel()
    print("All readings", button.frame)
    func capture(_ name: String) throws {
      let bitmap = button.bitmapImageRepForCachingDisplay(in: button.bounds)!
      button.cacheDisplay(in: button.bounds, to: bitmap)
      let out = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: bitmap.pixelsWide, pixelsHigh: bitmap.pixelsHigh,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
      out.size = button.bounds.size
      NSGraphicsContext.saveGraphicsState()
      NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: out)
      let dark = button.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
      (dark ? NSColor.black : .white).setFill()
      button.bounds.fill()
      bitmap.draw(
        in: button.bounds, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false,
        hints: nil)
      NSGraphicsContext.restoreGraphicsState()
      try out.representation(using: .png, properties: [:])!.write(
        to: URL(filePath: "work/" + name + ".png"))
    }
    button.appearance = NSAppearance(named: .aqua)
    try capture("ten-strip")
    button.appearance = NSAppearance(named: .darkAqua)
    try await Task.sleep(for: .milliseconds(200))
    try capture("ten-dark")
    button.appearance = nil
    session.start(seconds: 60, display: false)
    precondition(button.accessibilityLabel()?.hasPrefix("Watchie, Keep Awake is on") == true)
    precondition(
      button.subviews.compactMap { $0 as? NSImageView }.contains {
        $0.image === WatchieMark.awakeImage && $0.frame.maxX <= overlay.frame.minX
      })
    precondition(overlay.frame.maxX <= button.bounds.maxX && button.imagePosition == .noImage)
    try await Task.sleep(for: .milliseconds(200))
    try capture("awake-ten")
    session.stop()
    precondition(button.imagePosition == .noImage)
    session.start(seconds: 60, display: false)
    model.clearMenu()
    precondition(button.image === WatchieMark.awakeImage && button.image?.isTemplate == true)
    try await Task.sleep(for: .milliseconds(200))
    try capture("awake-icon")
    session.stop()
    precondition(button.image === WatchieMark.menuImage)
    precondition(button.accessibilityLabel()?.contains("Keep Awake") == false)
    precondition(button.title.isEmpty && Monitor(source: Fixture()).menuMetrics.isEmpty)
    model.pin(.network, enabled: true)
    model.pin(.memory, enabled: true)
    model.pin(.cpu, enabled: true)
    precondition(model.menuMetrics == [.network, .memory, .cpu])
    precondition(Monitor(source: Fixture()).menuMetrics == model.menuMetrics)
    try await Task.sleep(for: .milliseconds(350))
    print("Three readings", button.frame, button.title)
    try capture("three-strip")
    let start = ContinuousClock.now
    delegate.toggle()
    delegate.panel.contentViewController?.view.window?.displayIfNeeded()
    print("First open", start.duration(to: .now))
    try await Task.sleep(for: .milliseconds(450))
    precondition(delegate.panel.isShown && model.visible && button.image != nil)
    print("Open", delegate.panel.contentSize)
    let allSize = delegate.panel.contentSize
    let theme = model.theme
    for (name, expected) in [("Dark", NSAppearance.Name.darkAqua), ("Light", .aqua)] {
      model.theme = name
      try await Task.sleep(for: .milliseconds(200))
      let frame = delegate.panel.contentViewController?.view.window?.contentView?.superview
      precondition(frame?.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == expected)
    }
    model.theme = theme
    model.pin(.network, enabled: false)
    model.setVisible(.memory, false)
    precondition(model.menuMetrics == [.cpu])
    model.pin(.memory, enabled: true)
    precondition(model.metrics.contains(.memory) && model.menuMetrics == [.cpu, .memory])
    model.clearMenu()
    let originalHidden = model.hidden
    for hidden in ["CPU", "Memory", "CPU,Memory"] {
      model.hidden = hidden
      try await Task.sleep(for: .milliseconds(250))
      let size = delegate.panel.contentSize
      precondition(size.width == allSize.width)
      precondition(
        hidden.contains(",") ? size.height < allSize.height : size.height == allSize.height)
    }
    model.hidden = originalHidden
    model.selection = .cpu
    try await Task.sleep(for: .milliseconds(350))
    print("Detail", delegate.panel.contentSize)
    model.settings = true
    try await Task.sleep(for: .milliseconds(350))
    print("Settings", delegate.panel.contentSize)
    let list = delegate.panel.contentSize.height
    model.settingsSection = .general
    try await Task.sleep(for: .milliseconds(300))
    precondition(delegate.panel.contentSize.height < list)
    model.settingsSection = .metrics
    delegate.sleeping()
    precondition(model.stale && model.history.isEmpty)
    delegate.waking()
    try await Task.sleep(for: .milliseconds(150))
    precondition(!model.stale && model.latest.readings.count == Metric.allCases.count)
    model.back()
    precondition(!model.settings && model.selection == .cpu)
    model.back()
    precondition(model.selection == nil && delegate.panel.isShown)
    model.back()
    try await Task.sleep(for: .milliseconds(450))
    precondition(!delegate.panel.isShown && !model.visible)
    for iteration in 0..<5 {
      let start = ContinuousClock.now
      delegate.toggle()
      delegate.panel.contentViewController?.view.window?.displayIfNeeded()
      precondition(
        delegate.panel.isShown
          && delegate.item.button?.accessibilityLabel()?.hasPrefix("Watchie") == true)
      print("Warm open", iteration, start.duration(to: .now))
      delegate.toggle()
      try await Task.sleep(for: .milliseconds(120))
      precondition(!delegate.panel.isShown)
    }
    model.pause()
    model.stale = false
    // SHOTS=1 takes the pictures for the docs as macOS draws them, which needs Screen Recording.
    let shots = ProcessInfo.processInfo.environment["SHOTS"] != nil
    let window = NSWindow(
      contentRect: .init(x: 0, y: 0, width: 406, height: 500),
      styleMask: shots ? [.titled, .fullSizeContentView] : .borderless,
      backing: .buffered, defer: false)
    let host = NSHostingView(rootView: Panel(model: model))
    host.safeAreaRegions = []
    window.contentView = host
    window.titleVisibility = .hidden
    window.titlebarAppearsTransparent = true
    window.backgroundColor = .windowBackgroundColor
    if shots {
      let sharpest = NSScreen.screens.max { $0.backingScaleFactor < $1.backingScaleFactor }!
      window.setFrameOrigin(
        NSPoint(x: sharpest.frame.minX + 100, y: sharpest.frame.minY + 100))
      NSApp.setActivationPolicy(.regular)
      NSApp.activate(ignoringOtherApps: true)
      window.makeKeyAndOrderFront(nil)
    } else {
      window.orderBack(nil)
    }
    for name in [
      "pending-overview", "overview", "dark", "past-limit", "opaque", "transparent", "featured",
      "thermal", "pending-cpu", "cpu", "temperature", "io", "metrics", "metrics-dark", "general",
      "alerts", "awake", "awake-active",
    ] {
      window.appearance = NSAppearance(named: name.hasSuffix("dark") ? .darkAqua : .aqua)
      model.transparency = ["opaque": 0.0, "transparent": 1.0][name] ?? 0.06
      model.alerts.configure(.temperature, limit: name == "past-limit" ? 40 : nil)
      if name == "featured" {
        model.feature(.network, on: .left)
        model.feature(.battery, on: .right)
      }
      if name == "thermal" {
        model.feature(.thermal, on: .left)
        model.feature(.disk, on: .right)
      }
      if name == "cpu" || name == "pending-cpu" {
        model.restoreFeatured()
        model.selection = .cpu
        model.pause()
        model.stale = false
      }
      if name == "temperature" || name == "io" {
        model.selection = name == "temperature" ? .temperature : .io
        model.pause()
        model.stale = false
      }
      if name == "metrics" {
        model.settings = true
        model.settingsSection = .metrics
        for m in [Metric.cpu, .memory] { model.pin(m, enabled: true) }
      }
      if name == "alerts" { model.settingsSection = .alerts }
      if name == "awake" { model.settingsSection = .awake }
      if name == "awake-active" { session.start() }
      if name == "general" { model.settingsSection = .general }
      model.latest = await model.source.sample(model.metrics, detail: model.selection)
      for (metric, reading) in model.latest.readings {
        model.history[metric] = History()
        for index in 0..<40 {
          let level =
            index == 39
            ? reading.value!
            : (reading.value ?? 0)
              * ([Metric.disk, .battery, .memory].contains(metric)
                ? 1.0 - Double(39 - index) * 0.001
                : (0.95 + 0.40 * sin(Double(index) * 0.4) + 0.42 * cos(Double(index * index))))
          model.history[metric, default: History()].append(
            Reading(level, ""), at: 720_000_000 + Double(index * 2))
        }
      }
      if name.hasPrefix("pending-") {
        model.latest = Sample()
        model.history = [:]
      }
      try await Task.sleep(for: .milliseconds(350))
      window.setContentSize(host.fittingSize)
      window.displayIfNeeded()
      let rect = host.bounds
      print(name, rect)
      precondition(rect.width == 406 && rect.height > 250)
      if shots {
        try await Task.sleep(for: .milliseconds(250))
        let camera = try Process.run(
          URL(filePath: "/usr/sbin/screencapture"),
          arguments: ["-x", "-l\(window.windowNumber)", "work/" + name + ".png"])
        while camera.isRunning { try await Task.sleep(for: .milliseconds(20)) }
        continue
      }
      let bitmap = host.bitmapImageRepForCachingDisplay(in: rect)!
      host.cacheDisplay(in: rect, to: bitmap)
      try bitmap.representation(using: .png, properties: [:])!.write(
        to: URL(filePath: "work/" + name + ".png"))
    }
    session.stop()
    model.clearMenu()
    if shots { return }
    let opaque = try Data(contentsOf: URL(filePath: "work/opaque.png"))
    let transparent = try Data(contentsOf: URL(filePath: "work/transparent.png"))
    if !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
      && !NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
    {
      precondition(opaque != transparent)
    }
    model.transparency = saved
  }
  @MainActor static func darkDisplay() async throws {
    let recorder = Recorder()
    let model = Monitor(source: recorder)
    let rate = model.rate
    model.hidden = ""
    model.rate = 1
    let wait = ProcessInfo.processInfo.isLowPowerModeEnabled ? 6 : 2.2
    try await Task.sleep(for: .milliseconds(200))
    var requests = await recorder.requests
    precondition(requests.last == Metric.allCases)
    model.dark = true
    try await Task.sleep(for: .milliseconds(100))
    await recorder.clear()
    try await Task.sleep(for: .seconds(wait))
    requests = await recorder.requests
    precondition(requests.isEmpty)
    model.dark = false
    try await Task.sleep(for: .milliseconds(200))
    requests = await recorder.requests
    precondition(requests.last == Metric.allCases)
    model.alerts.authorization = .authorized
    model.alerts.configure(.io, limit: 1)
    model.dark = true
    try await Task.sleep(for: .milliseconds(100))
    await recorder.clear()
    try await Task.sleep(for: .seconds(wait))
    requests = await recorder.requests
    let watched = requests.count
    precondition(watched >= 1 && requests.allSatisfy { $0 == [.io] })
    // The alert already fired in the dark, so the same high reading cannot fire it again.
    let busy = Sample(readings: [.io: Reading(100_000_000)])
    for _ in 0..<2 { precondition(!model.alerts.shouldNotify(.io, sample: busy)) }
    model.visible = true
    model.dark = false
    try await Task.sleep(for: .milliseconds(200))
    requests = await recorder.requests
    precondition(requests.last == Metric.allCases)
    model.alerts.configure(.io, limit: nil)
    model.rate = rate
    model.pause()
    print("Dark display: no alerts, no samples. With an alert:", watched, "samples of it")
  }
  @MainActor static func processRows() async throws {
    let model = Monitor()
    let rate = model.rate
    model.rate = 10
    model.visible = true
    let start = ContinuousClock.now
    model.selection = .cpu
    while model.latest.processes.isEmpty && start.duration(to: .now) < .seconds(3) {
      try await Task.sleep(for: .milliseconds(10))
    }
    let elapsed = start.duration(to: .now)
    print("Process rows at a 10 s refresh", elapsed)
    precondition(elapsed < .seconds(1) && model.latest.restricted)
    model.rate = rate
    model.pause()
  }
}
