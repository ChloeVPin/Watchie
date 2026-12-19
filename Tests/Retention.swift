import AppKit

private func footprint() -> Int {
  var info = task_vm_info_data_t()
  var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / 4)
  let status = withUnsafeMutablePointer(to: &info) { ptr in
    ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
      task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
    }
  }
  precondition(status == KERN_SUCCESS)
  return Int(info.phys_footprint) / 1_048_576
}

private struct AllMetricsProbe: Sampling {
  let source = Collector()
  func reset() async { await source.reset() }
  func sample(_ metrics: [Metric], detail: Metric?) async -> Sample {
    precondition(metrics == Metric.allCases)
    return await source.sample(metrics, detail: detail)
  }
}

@main struct Retention {
  @MainActor static func main() {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    Task { @MainActor in
      let model = Monitor(source: AllMetricsProbe())
      let delegate = Delegate(monitor: model)
      delegate.applicationDidFinishLaunching(
        Notification(name: NSApplication.didFinishLaunchingNotification))
      let hosts = NSHashTable<NSViewController>.weakObjects()
      let panels = NSHashTable<NSPopover>.weakObjects()
      precondition(model.menuMetrics == Metric.allCases && model.rate == 1)
      try? await Task.sleep(for: .seconds(2))
      print("baseline", footprint())
      for i in 1...20 {
        delegate.toggle()
        precondition(delegate.panel.isShown)
        panels.add(delegate.panel)
        hosts.add(delegate.panel.contentViewController!)
        try? await Task.sleep(for: .milliseconds(220))
        if i.isMultiple(of: 2) {
          model.settings = true
          model.settingsSection = .overview
        } else {
          model.selection = .cpu
        }
        try? await Task.sleep(for: .milliseconds(280))
        delegate.panel.close()
        try? await Task.sleep(for: .milliseconds(300))
        print(
          "closed", i, footprint(), "live hosts", hosts.allObjects.count, "panels",
          panels.allObjects.count)
      }
      try? await Task.sleep(for: .seconds(5))
      print(
        "settled", footprint(), "live hosts", hosts.allObjects.count, "panels",
        panels.allObjects.count)
      precondition(hosts.allObjects.isEmpty && panels.allObjects.isEmpty)
      if ProcessInfo.processInfo.isLowPowerModeEnabled {
        print("Skipping one-second cadence check in Low Power Mode")
        exit(0)
      }
      var samples = [Date]()
      let update = model.changed
      model.changed = {
        update()
        precondition(model.latest.readings.count == Metric.allCases.count)
        samples.append(Date())
      }
      try? await Task.sleep(for: .seconds(15))
      precondition(samples.count > 1)
      let elapsed = samples.last!.timeIntervalSince(samples.first!)
      let period = elapsed / Double(samples.count - 1)
      print("closed-panel samples", samples.count, "seconds per sample", period)
      precondition((14...16).contains(samples.count) && (0.97...1.03).contains(period))
      exit(0)
    }
    app.run()
  }
}
