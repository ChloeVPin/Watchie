import AppKit

@main struct Launch {
  @MainActor static func main() async throws {
    let local = URL(filePath: FileManager.default.currentDirectoryPath).appending(
      path: "work/Build/Build/Products/Release/Watchie.app")
    let apps = [local, URL(filePath: "/Applications/Stats.app")]
    for url in apps {
      guard let id = Bundle(url: url)?.bundleIdentifier,
        NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty
      else {
        print("Both apps must be built and closed before timing launch.")
        return
      }
    }
    for round in 0..<4 {
      for url in round.isMultiple(of: 2) ? apps : Array(apps.reversed()) {
        let options = NSWorkspace.OpenConfiguration()
        options.activates = false
        options.createsNewApplicationInstance = true
        let start = ContinuousClock.now
        let app = try await NSWorkspace.shared.openApplication(at: url, configuration: options)
        while !app.isFinishedLaunching && start.duration(to: .now) < (.seconds(8)) {
          try await Task.sleep(for: .milliseconds(5))
        }
        print(url.lastPathComponent, round, app.isFinishedLaunching, start.duration(to: .now))
        try await Task.sleep(for: .seconds(1))
        guard app.terminate() else { return }
        for _ in 0..<100 where !app.isTerminated { try await Task.sleep(for: .milliseconds(50)) }
        guard app.isTerminated else { return }
      }
    }
  }
}
