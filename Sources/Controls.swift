import IOKit.pwr_mgt
import ServiceManagement
import SwiftUI
import UserNotifications

@MainActor @Observable final class AwakeSession {
  private var token: IOPMAssertionID = 0 { didSet { changed() } }
  @ObservationIgnored var changed: () -> Void = {}
  private var expiration: Task<Void, Never>?
  private(set) var end: Date?
  private(set) var display = false
  var error: String?
  var active: Bool { token != 0 }
  private static let resumeKey = "untilStoppedDisplay"

  func resume() {
    guard let display = UserDefaults.standard.object(forKey: Self.resumeKey) as? Bool else {
      return
    }
    start(seconds: nil, display: display)
  }

  func start(seconds: TimeInterval? = nil, display: Bool = true) {
    guard seconds.map({ $0.isFinite && $0 > 0 }) ?? true else {
      error = "Choose a future time."
      return
    }
    var next: IOPMAssertionID = 0
    let kind =
      display
      ? kIOPMAssertionTypePreventUserIdleDisplaySleep : kIOPMAssertionTypePreventUserIdleSystemSleep
    let result = IOPMAssertionCreateWithDescription(
      kind as CFString, "Watchie Keep Awake" as CFString, nil, nil, nil, seconds ?? 0,
      seconds == nil ? nil : kIOPMAssertionTimeoutActionRelease as CFString, &next)
    guard result == kIOReturnSuccess else {
      error = "macOS declined the sleep assertion (\(result))."
      return
    }
    release()
    UserDefaults.standard.set(seconds == nil ? display : nil, forKey: Self.resumeKey)
    self.display = display
    token = next
    if let seconds {
      end = Date().addingTimeInterval(seconds)
      expiration = Task { [weak self] in
        do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
        guard !Task.isCancelled else { return }
        self?.stop()
      }
    }
  }
  func stop() {
    UserDefaults.standard.removeObject(forKey: Self.resumeKey)
    release()
  }

  func release() {
    expiration?.cancel()
    expiration = nil
    if active { IOPMAssertionRelease(token) }
    token = 0
    end = nil
    error = nil
  }
  func checkTime() {
    if let end, end <= Date() { stop() }
  }
}

struct AlertGate {
  private var over = 0
  private var sent = false
  private var last: Date?
  mutating func interrupt() { over = 0 }
  mutating func trigger(_ value: Double?, limit: Double, low: Bool, now: Date) -> Bool {
    guard let value, value.isFinite else {
      over = 0
      return false
    }
    guard low ? value <= limit : value >= limit else {
      over = 0
      sent = false
      return false
    }
    over = min(over + 1, 2)
    guard over >= 2, !sent, now.timeIntervalSince(last ?? .distantPast) >= 300 else { return false }
    sent = true
    last = now
    return true
  }
}

extension Metric {
  var alertRange: ClosedRange<Double> {
    switch self {
    case .temperature: 30...115
    case .fans: 500...10000
    case .io, .network: 1...5000
    case .thermal: 1...3
    default: 1...100
    }
  }
  var suggestedLimit: Double {
    switch self {
    case .battery: 20
    case .thermal: 2
    case .temperature: 90
    case .fans: 4500
    case .network: 50
    case .io: 500
    default: 90
    }
  }
  var alertUnit: Double { self == .network || self == .io ? 1_000_000 : 1 }
  func limitLabel(_ limit: Double) -> String {
    if alertUnit > 1 { return "\(Int(limit)) MB/s" }
    return display(limit)
  }
}

@MainActor @Observable final class Alerts: NSObject, UNUserNotificationCenterDelegate {
  private(set) var limits: [String: Double] =
    UserDefaults.standard.dictionary(forKey: "thresholds") as? [String: Double] ?? [:]
  private var gates: [Metric: AlertGate] = [:]
  var authorization: UNAuthorizationStatus = .notDetermined
  var message: String?
  var requesting = false
  var enabled: Bool { authorization == .authorized || authorization == .provisional }
  var monitored: [Metric] { enabled ? Metric.allCases.filter { limits[$0.rawValue] != nil } : [] }
  private var bundled: Bool { Bundle.main.bundleURL.pathExtension == "app" }
  func connect(renewing: Bool = false) {
    guard bundled else { return }
    UNUserNotificationCenter.current().delegate = self
    Task {
      await update()
      // The permission belonged to the old bundle ID. Without a new one, saved alerts stay silent.
      if renewing, !limits.isEmpty, authorization == .notDetermined { await authorize() }
    }
  }
  func update() async {
    guard bundled else { return }
    let status = await UNUserNotificationCenter.current().notificationSettings()
      .authorizationStatus
    if status != authorization { message = nil }
    authorization = status
  }
  func authorize() async {
    guard bundled, !requesting else { return }
    requesting = true
    defer { requesting = false }
    do {
      _ = try await UNUserNotificationCenter.current().requestAuthorization(options: [
        .alert, .sound,
      ])
      await update()
      message = nil
    } catch {
      // The permission callback can precede the saved macOS decision.
      await update()
      if authorization == .notDetermined {
        try? await Task.sleep(for: .seconds(1))
        await update()
      }
      if authorization == .notDetermined { message = error.localizedDescription }
    }
  }
  func configure(_ metric: Metric, limit: Double?) {
    limits[metric.rawValue] = limit?.clamped(to: metric.alertRange)
    gates[metric] = nil
    UserDefaults.standard.set(limits, forKey: "thresholds")
  }
  func reset() { for metric in gates.keys { gates[metric]?.interrupt() } }
  func evaluate(_ sample: Sample, requested: [Metric]) {
    for metric in requested where shouldNotify(metric, sample: sample) {
      guard let value = sample.readings[metric]?.value, let limit = limits[metric.rawValue] else {
        continue
      }
      let low = metric == .battery
      let body =
        "\(metric.name) is \(metric.display(value)). Alert set for \(metric.limitLabel(limit)) or \(low ? "below":"above")."
      Task { await post(body, id: metric.rawValue) }
    }
  }
  func shouldNotify(_ metric: Metric, sample: Sample) -> Bool {
    guard enabled, let limit = limits[metric.rawValue] else { return false }
    return gates[metric, default: AlertGate()].trigger(
      sample.readings[metric]?.value, limit: limit * metric.alertUnit, low: metric == .battery,
      now: Date())
  }
  func post(_ body: String, id: String) async {
    guard bundled, enabled else { return }
    let content = UNMutableNotificationContent()
    content.title = id == "test" ? "Watchie test" : "Watchie · \(id)"
    content.body = body
    content.sound = .default
    do {
      try await UNUserNotificationCenter.current().add(
        UNNotificationRequest(identifier: "Watchie." + id, content: content, trigger: nil))
      if id == "test" { message = "Test submitted to macOS. Focus may silence it." }
    } catch { message = error.localizedDescription }
  }
  nonisolated func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification
  ) async -> UNNotificationPresentationOptions { [.banner, .list, .sound] }
}

// ServiceManagement only answers for the current bundle ID. The older list of login items still
// shows the one that 0.1.0 registered, so replace it with one for this bundle ID.
@MainActor enum LoginItem {
  static func isOurs(_ item: URL, app: URL, id: String?) -> Bool {
    item.standardizedFileURL.path == app.standardizedFileURL.path || id == Preferences.firstDomain
  }
  @available(macOS, deprecated: 14, message: "Only for the first launch after 0.1.0")
  static func carryOver() {
    guard SMAppService.mainApp.status != .enabled,
      // The value of kLSSharedFileListSessionLoginItems, a global that Swift 6 does not accept.
      let list = LSSharedFileListCreate(
        nil, "com.apple.LSSharedFileList.SessionLoginItems" as CFString, nil)?.takeRetainedValue(),
      let items = LSSharedFileListCopySnapshot(list, nil)?.takeRetainedValue()
        as? [LSSharedFileListItem]
    else { return }
    let quietly = UInt32(
      kLSSharedFileListNoUserInteraction | kLSSharedFileListDoNotMountVolumes)
    let old = items.filter {
      guard
        let url = LSSharedFileListItemCopyResolvedURL($0, quietly, nil)?.takeRetainedValue() as URL?
      else { return false }
      return isOurs(url, app: Bundle.main.bundleURL, id: Bundle(url: url)?.bundleIdentifier)
    }
    guard !old.isEmpty else { return }
    for item in old { LSSharedFileListItemRemove(list, item) }
    try? SMAppService.mainApp.register()
  }
}

struct AwakeSettings: View {
  let session: AwakeSession
  @State private var duration = 0
  @State private var date = Date().addingTimeInterval(7200)
  @State private var display = true
  var body: some View {
    Form {
      Section {
        if session.active {
          Label(
            session.display ? "Mac and display awake" : "Mac awake",
            systemImage: "cup.and.saucer.fill")
          if let end = session.end {
            LabeledContent("Ends") { Text(end.formatted(date: .abbreviated, time: .shortened)) }
          } else {
            Text("Until stopped · Resumes when Watchie opens")
          }
          Button("Stop Keep Awake") { session.stop() }
        } else {
          Picker("Duration", selection: $duration) {
            Text("15 minutes").tag(15)
            Text("1 hour").tag(60)
            Text("4 hours").tag(240)
            Text("8 hours").tag(480)
            Text("24 hours").tag(1440)
            Text("Until a date and time…").tag(-1)
            Text("Until stopped").tag(0)
          }
          if duration == -1 {
            DatePicker(
              "End", selection: $date, in: Date()..., displayedComponents: [.date, .hourAndMinute])
          }
          Toggle("Keep display on", isOn: $display)
          Button("Start Keep Awake") {
            session.start(
              seconds: duration == 0
                ? nil : duration == -1 ? date.timeIntervalSinceNow : Double(duration) * 60,
              display: display)
          }.buttonStyle(.borderedProminent)
        }
        if let error = session.error { Text(error).foregroundStyle(.red) }
      } header: {
        Text("Keep Awake")
      } footer: {
        Text(
          "Only “Until stopped” resumes when Watchie reopens. Closing the lid or choosing Sleep still works. Keeping the display on uses more battery."
        )
      }
    }.formStyle(.grouped).scrollContentBackground(.hidden).scrollDisabled(true)
      .fixedSize(horizontal: false, vertical: true)
  }
}

struct AlertSettings: View {
  let model: Monitor
  var alerts: Alerts { model.alerts }
  var body: some View {
    Form {
      Section {
        if alerts.enabled {
          Button("Send Test Notification") {
            Task { await alerts.post("Local notifications are working.", id: "test") }
          }
        } else if alerts.authorization == .denied {
          Text("Notifications are off for Watchie.")
          Button("Open Notification Settings") {
            if let url = URL(
              string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")
            {
              NSWorkspace.shared.open(url)
            }
          }
        } else {
          Button("Allow Notifications…") { Task { await alerts.authorize() } }.disabled(
            alerts.requesting)
        }
        if let message = alerts.message { Text(message).font(.caption) }
      } header: {
        Text("Notifications")
      } footer: {
        Text(
          "Alerts fire after two consecutive samples. A reading must recover before another alert, with a five-minute minimum between alerts."
        )
      }
      Section("Thresholds") {
        ForEach(model.metrics) { metric in
          let key = metric.rawValue
          let limit = alerts.limits[key]
          let noFan = metric == .fans && Hardware.fanless
          VStack(alignment: .leading, spacing: 6) {
            Toggle(
              isOn: Binding(
                get: { alerts.limits[key] != nil },
                set: { alerts.configure(metric, limit: $0 ? metric.suggestedLimit : nil) })
            ) {
              Label(noFan ? "Fans · fanless Mac" : metric.name, systemImage: metric.symbol)
            }.disabled(noFan || (!alerts.enabled && limit == nil))
            if let limit {
              Stepper(
                value: Binding(
                  get: { alerts.limits[key] ?? limit }, set: { alerts.configure(metric, limit: $0) }
                ), in: metric.alertRange,
                step: metric == .fans ? 100 : metric.alertUnit > 1 ? 10 : 1
              ) {
                Text(
                  (metric == .battery ? "At or below " : "At or above ") + metric.limitLabel(limit)
                ).monospacedDigit()
              }
            }
          }
        }
      }
    }.formStyle(.grouped).scrollContentBackground(.hidden).frame(height: 485)
      .task { await alerts.update() }
  }
}
