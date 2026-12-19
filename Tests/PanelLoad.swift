import AppKit

@main struct PanelLoad {
  @MainActor static func main() {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    Task { @MainActor in
      let model = Monitor()
      let delegate = Delegate(monitor: model)
      delegate.applicationDidFinishLaunching(
        Notification(name: NSApplication.didFinishLaunchingNotification))
      model.clearMenu()
      let pinned: [Metric] = [.cpu, .memory, .disk]
      for metric in pinned { model.pin(metric, enabled: true) }
      let wait = ProcessInfo.processInfo.isLowPowerModeEnabled ? 6 : 3
      try? await Task.sleep(for: .seconds(wait))
      precondition(!model.visible && model.latest.processes.isEmpty)
      for metric in pinned {
        let count = model.history[metric]?.points.count ?? 0
        precondition(count >= (metric == .cpu ? 1 : 2))
        print("Closed panel", metric.rawValue, count)
      }
      precondition((model.history[.thermal]?.points.count ?? 0) == 1)
      precondition(delegate.item.button?.title.contains("RAM") == true)
      model.clearMenu()
      let start = ContinuousClock.now
      delegate.toggle()
      delegate.panel.contentViewController?.view.window?.displayIfNeeded()
      print("Initial show", start.duration(to: .now))
      precondition(delegate.panel.isShown)
      try? await Task.sleep(for: .seconds(3))
      for m in Metric.allCases {
        model.feature(m, on: .left)
        precondition(model.topMetrics.first == m && model.topMetrics.count == 2)
        precondition(!model.rows.contains(m) && model.rows.count == Metric.allCases.count - 2)
        model.selection = m
        try? await Task.sleep(for: .milliseconds(200))
        print(m.rawValue, delegate.panel.contentSize)
        precondition(delegate.panel.isShown && delegate.panel.contentSize.height > 200)
      }
      model.restoreFeatured()
      model.selection = .cpu
      for _ in 0..<22 {
        try? await Task.sleep(for: .seconds(1))
        precondition(delegate.panel.isShown && model.visible)
      }
      print("CPU samples", model.history[.cpu]?.points.count ?? 0)
      precondition(model.latest.processes.count > 0)
      delegate.toggle()
      exit(0)
    }
    app.run()
  }
}
