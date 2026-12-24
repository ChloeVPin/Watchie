import SwiftUI

@MainActor @Observable final class Monitor {
  let source: any Sampling
  var latest = Sample()
  var history: [Metric: History] = [:]
  var selection: Metric? { didSet { if oldValue != selection { refresh() } } }
  let alerts = Alerts()
  let awake = AwakeSession()
  var settings = false
  enum SettingsSection { case metrics, alerts, awake, general }
  var settingsSection = SettingsSection.metrics
  var visible = false
  var stale = false
  // Nobody reads a dark display, so only the metrics with an alert are sampled until it lights up.
  var dark = false { didSet { if oldValue != dark { refresh() } } }
  var hidden = UserDefaults.standard.string(forKey: "hidden") ?? "" {
    didSet {
      save(hidden, "hidden")
      if let selection, !metrics.contains(selection) { self.selection = nil }
      if !menuMetrics.allSatisfy(metrics.contains) {
        menuMetrics.removeAll { !metrics.contains($0) }
      }
      for metric in Metric.allCases where !metrics.contains(metric) {
        if alerts.limits[metric.rawValue] != nil { alerts.configure(metric, limit: nil) }
        history.removeValue(forKey: metric)
        latest.readings.removeValue(forKey: metric)
      }
      refresh()
    }
  }
  var rate = Preferences.interval(UserDefaults.standard.integer(forKey: "rate")) {
    didSet {
      save(rate, "rate")
      refresh()
    }
  }
  private(set) var menuMetrics: [Metric] {
    didSet {
      guard oldValue != menuMetrics else { return }
      save(menuMetrics.map(\.rawValue).joined(separator: ","), "menuMetrics")
      changed()
      refresh()
    }
  }
  var menuReadings: MenuReadings {
    MenuReadings(metrics: menuMetrics, sample: latest, stale: stale, awake: awake.active)
  }
  func pin(_ metric: Metric, enabled: Bool) {
    guard enabled != menuMetrics.contains(metric) else { return }
    if enabled {
      setVisible(metric, true)
      menuMetrics.append(metric)
    } else {
      menuMetrics.removeAll { $0 == metric }
    }
  }
  func clearMenu() { menuMetrics = [] }
  var theme = UserDefaults.standard.string(forKey: "theme") ?? "System" {
    didSet {
      save(theme, "theme")
      themed()
    }
  }
  var appearance: NSAppearance? {
    theme == "Dark"
      ? NSAppearance(named: .darkAqua) : theme == "Light" ? NSAppearance(named: .aqua) : nil
  }
  var transparency = (UserDefaults.standard.object(forKey: "transparency") as? Double ?? 0.06)
    .clamped(to: 0...1)
  {
    didSet { save(transparency, "transparency") }
  }
  private(set) var featured = FeaturedMetrics(
    saved: UserDefaults.standard.stringArray(forKey: "featuredMetrics"))
  {
    didSet { save(featured.ordered.map(\.rawValue), "featuredMetrics") }
  }
  var topMetrics: [Metric] { featured.ordered.filter(metrics.contains) }
  // What this Mac can measure. A pinned reading stays in reach, so it can be turned off.
  var available: [Metric] {
    Metric.allCases.filter { latest.readings[$0]?.absent != true || menuMetrics.contains($0) }
  }
  var rows: [Metric] {
    metrics.filter {
      !featured.ordered.contains($0) && latest.readings[$0]?.absent != true
        && !($0 == .thermal && sharesRow)
    }
  }
  // Thermal pressure puts a temperature in context, so it joins that row once both have a reading.
  var sharesRow: Bool {
    !featured.ordered.contains(.thermal)
      && [Metric.temperature, .thermal].allSatisfy {
        metrics.contains($0) && latest.readings[$0]?.value != nil
      }
  }
  func note(_ metric: Metric) -> String {
    let note = latest.readings[metric]?.note ?? ""
    guard metric == .temperature, sharesRow, let level = latest.readings[.thermal]?.value else {
      return note
    }
    return note + " · " + Metric.thermal.display(level)
  }
  // Past the limit of an alert the user set, whether or not notifications are allowed.
  func isPastLimit(_ metric: Metric) -> Bool {
    if metric == .temperature, sharesRow, isPastLimit(.thermal) { return true }
    guard let limit = alerts.limits[metric.rawValue], let value = latest.readings[metric]?.value
    else { return false }
    let edge = limit * metric.alertUnit
    return metric == .battery ? value <= edge : value >= edge
  }
  func feature(_ metric: Metric, on side: FeaturedMetrics.Side) {
    setVisible(metric, true)
    featured[side] = metric
  }
  func restoreFeatured() {
    featured = FeaturedMetrics()
    let names = Metric.allCases.filter { !metrics.contains($0) && !featured.ordered.contains($0) }
    let updated = names.map(\.rawValue).joined(separator: ",")
    if hidden != updated { hidden = updated }
  }
  func setVisible(_ metric: Metric, _ visible: Bool) {
    let current = metrics
    guard current.contains(metric) != visible, visible || current.count > 1 else { return }
    hidden = Metric.allCases.filter { $0 == metric ? !visible : !current.contains($0) }.map(
      \.rawValue
    ).joined(separator: ",")
  }
  var metrics: [Metric] { Preferences.enabled(hidden) }

  var changed: () -> Void = {}
  var themed: () -> Void = {}
  var dismiss: () -> Void = {}
  func back() {
    if settings {
      settings = false
      refresh()
    } else if selection != nil {
      selection = nil
    } else {
      dismiss()
    }
  }
  @ObservationIgnored private var loop: Task<Void, Never>?
  private var last: Date?
  private var lastFull: Date?
  init(source: any Sampling = Collector()) {
    self.source = source
    let defaults = UserDefaults.standard
    menuMetrics = Preferences.menu(
      defaults.string(forKey: "menuMetrics"), legacy: defaults.string(forKey: "label"),
      hidden: defaults.string(forKey: "hidden") ?? "")
    if !["Light", "Dark", "System"].contains(theme) { theme = "System" }
  }
  private func save(_ value: Any, _ key: String) { UserDefaults.standard.set(value, forKey: key) }
  func pause() {
    loop?.cancel()
    alerts.reset()
    lastFull = nil
    stale = true
    latest = Sample()
    history = [:]
    changed()
  }
  func refresh(reset: Bool = false) {
    loop?.cancel()
    loop = Task(priority: visible ? .userInitiated : .utility) {
      guard !Task.isCancelled else { return }
      if reset { await source.reset() }
      // Align the recurring samples with whole seconds for coalescing with other system work.
      var deadline =
        ContinuousClock.now
        - .seconds(Date().timeIntervalSinceReferenceDate.remainder(dividingBy: 1))
      while !Task.isCancelled {
        let period = ProcessInfo.processInfo.isLowPowerModeEnabled ? max(5, rate) : rate
        let watched = alerts.monitored
        let enabled = dark ? metrics.filter(watched.contains) : metrics
        if enabled.isEmpty { return }
        let priority = enabled.filter { menuMetrics.contains($0) || watched.contains($0) }
        let delay = visible || !priority.isEmpty ? period : max(period, 10)
        // Alerts keep sampling in the dark. The other metrics then have a gap when the display wakes.
        if let seen = dark ? last : lastFull,
          Date().timeIntervalSince(seen) > Double(max(delay * 3, 30))
        {
          pauseForGap()
          await source.reset()
        }
        let full =
          !dark
          && (visible || priority.isEmpty || priority.count == enabled.count
            || Date().timeIntervalSince(lastFull ?? .distantPast) >= 9.8)
        let requested = full ? enabled : priority
        let result = await source.sample(requested, detail: visible && !settings ? selection : nil)
        guard !Task.isCancelled else { return }
        alerts.evaluate(result, requested: requested)
        let now = Date()
        if full { lastFull = now }
        for metric in requested {
          history[metric, default: History()].append(
            result.readings[metric] ?? Reading(), at: now.timeIntervalSinceReferenceDate)
        }
        last = now
        if full {
          latest = result
        } else {
          latest.readings.merge(result.readings) { _, new in new }
        }
        stale = false
        changed()
        if result.warming {
          try? await Task.sleep(for: .milliseconds(600))
          continue
        }
        // A late coalesced timer must not permanently shift the sampling cadence.
        deadline += .seconds(delay)
        if deadline <= .now { deadline = .now + .seconds(delay) }
        try? await Task.sleep(until: deadline, tolerance: .milliseconds(150), clock: .continuous)
      }
    }
  }
  private func pauseForGap() {
    alerts.reset()
    lastFull = nil
    stale = true
    history = [:]
    latest = Sample()
    changed()
  }
}

@MainActor enum WatchieMark {
  static let menuImage: NSImage = {
    // The source outline is 70 SVG units thick. Expand it equally on both edges at menu size.
    guard let url = Bundle.main.url(forResource: "Watchie Signal Outline", withExtension: "svg"),
      let svg = try? String(contentsOf: url, encoding: .utf8)
    else { return image }
    let adjusted = svg.replacingOccurrences(
      of: "<path ", with: "<path stroke=\"black\" stroke-width=\"10\" stroke-linejoin=\"round\" "
    )
    .replacingOccurrences(of: "0 0 665 423", with: "-5 -5 675 433")
    guard let mark = NSImage(data: Data(adjusted.utf8)) else { return image }
    mark.size = image.size
    mark.isTemplate = true
    mark.accessibilityDescription = "Watchie"
    return mark
  }()
  // The same mark with a small cup beside it, the symbol the panel uses for Keep Awake.
  static let awakeImage: NSImage = {
    let logo = menuImage
    guard
      let cup = NSImage(systemSymbolName: "cup.and.saucer.fill", accessibilityDescription: nil)?
        .withSymbolConfiguration(.init(pointSize: 9, weight: .semibold))
    else { return logo }
    let height = max(logo.size.height, cup.size.height)
    let size = NSSize(width: ceil(logo.size.width + 3 + cup.size.width), height: height)
    let mark = NSImage(size: size, flipped: false) { _ in
      logo.draw(
        in: NSRect(
          origin: NSPoint(x: 0, y: (height - logo.size.height) / 2), size: logo.size))
      cup.draw(
        in: NSRect(
          origin: NSPoint(x: logo.size.width + 3, y: (height - cup.size.height) / 2),
          size: cup.size))
      return true
    }
    mark.isTemplate = true
    mark.accessibilityDescription = "Watchie, Keep Awake is on"
    return mark
  }()
  static func menu(awake: Bool) -> NSImage { awake ? awakeImage : menuImage }
  static let image: NSImage = {
    guard let url = Bundle.main.url(forResource: "Watchie Signal Outline", withExtension: "svg"),
      let image = NSImage(contentsOf: url)
    else {
      preconditionFailure("Missing Watchie logo in app resources")
    }
    image.size = NSSize(width: 22, height: 22 * image.size.height / image.size.width)
    image.isTemplate = true
    image.accessibilityDescription = "Watchie"
    return image
  }()
}

private final class MenuLogoView: NSImageView {
  override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

// Keep the button and its accessibility label native. Replacing only the two-line
// bitmap avoids AppKit relaying out the entire status item on every tick.
private final class CompactReadingsView: NSView {
  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    render()
  }
  private let font = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .medium)
  private var lines: [CTLine] = []
  override func hitTest(_ point: NSPoint) -> NSView? { nil }
  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    render()
  }
  override func viewDidChangeBackingProperties() {
    super.viewDidChangeBackingProperties()
    render()
  }
  func render() {
    guard let window, let layer, bounds.width > 0 && bounds.height > 0 else { return }
    let scale = window.backingScaleFactor
    guard
      let ctx = CGContext(
        data: nil, width: Int(bounds.width * scale), height: Int(bounds.height * scale),
        bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return }
    ctx.scaleBy(x: scale, y: scale)
    effectiveAppearance.performAsCurrentDrawingAppearance { paint(ctx) }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    layer.contentsScale = scale
    layer.contents = ctx.makeImage()
    CATransaction.commit()
  }
  func update(_ title: String) -> CGFloat {
    let attributes: [NSAttributedString.Key: Any] = [
      .font: font,
      NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
    ]
    lines = title.split(separator: "\n").map {
      CTLineCreateWithAttributedString(
        NSAttributedString(string: String($0), attributes: attributes))
    }
    return ceil(lines.map { CTLineGetTypographicBounds($0, nil, nil, nil) }.max() ?? 0)
  }
  private func paint(_ context: CGContext) {
    context.textMatrix = .identity
    context.setFillColor(NSColor.labelColor.cgColor)
    for (index, line) in lines.enumerated() {
      context.textPosition = CGPoint(x: 0, y: bounds.midY + 2 - CGFloat(10 * index))
      CTLineDraw(line, context)
    }
  }
}

@MainActor final class Delegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
  let monitor: Monitor
  private var carriedOver = false
  override init() {
    if let id = Bundle.main.bundleIdentifier {
      carriedOver = Preferences.carryOver(from: Preferences.firstDomain, to: id)
    }
    monitor = Monitor()
    super.init()
  }
  init(monitor: Monitor) {
    self.monitor = monitor
    super.init()
  }
  private var currentPanel: NSPopover?
  var panel: NSPopover {
    if let currentPanel { return currentPanel }
    let newPanel = NSPopover()
    newPanel.behavior = .transient
    newPanel.animates = false
    newPanel.appearance = monitor.appearance
    newPanel.delegate = self
    currentPanel = newPanel
    return newPanel
  }
  let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
  func applicationDidFinishLaunching(_ notification: Notification) {
    guard let button = item.button else { return }
    monitor.alerts.connect(renewing: carriedOver)
    if carriedOver { LoginItem.carryOver() }
    button.target = self
    button.action = #selector(toggle)
    button.image = WatchieMark.menuImage
    button.imagePosition = .imageLeading
    button.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
    monitor.dismiss = { [weak self] in self?.currentPanel?.close() }
    monitor.changed = { [weak self] in self?.updateLabel() }
    monitor.awake.resume()
    monitor.awake.changed = { [weak self] in self?.updateLabel() }
    monitor.themed = { [weak self] in self?.currentPanel?.appearance = self?.monitor.appearance }
    updateLabel()
    monitor.refresh()
    let center = NSWorkspace.shared.notificationCenter
    center.addObserver(
      self, selector: #selector(sleeping), name: NSWorkspace.willSleepNotification, object: nil)
    center.addObserver(
      self, selector: #selector(waking), name: NSWorkspace.didWakeNotification, object: nil)
    center.addObserver(
      self, selector: #selector(darkened), name: NSWorkspace.screensDidSleepNotification,
      object: nil)
    center.addObserver(
      self, selector: #selector(lit), name: NSWorkspace.screensDidWakeNotification, object: nil)
  }
  func applicationWillTerminate(_ notification: Notification) { monitor.awake.release() }
  @objc func sleeping() { monitor.pause() }
  @objc func waking() {
    monitor.awake.checkTime()
    monitor.dark = false
    monitor.refresh(reset: true)
  }
  @objc func darkened() { monitor.dark = true }
  @objc func lit() { monitor.dark = false }
  private var lastLabel: MenuReadings?
  private var displayedMetrics: [Metric] = []
  private var menuLogo: NSImageView?
  private let compactView = CompactReadingsView()
  func updateLabel() {
    guard let button = item.button else { return }
    let readings = monitor.menuReadings
    guard lastLabel != readings else { return }
    let mark = WatchieMark.menu(awake: readings.awake)
    let changedSelection = displayedMetrics != monitor.menuMetrics || button.image !== mark
    let title = readings.title
    if changedSelection || lastLabel?.title != title {
      displayedMetrics = monitor.menuMetrics
      if button.image !== mark { button.image = mark }
      if title.contains("\n") {
        let width = compactView.update(title)
        if compactView.superview == nil {
          button.title = ""
          let logo = MenuLogoView(image: mark)
          logo.setAccessibilityElement(false)
          button.addSubview(logo)
          menuLogo = logo
          if compactView.layer == nil { compactView.layer = CALayer() }
          compactView.wantsLayer = true
          compactView.setAccessibilityElement(false)
          button.addSubview(compactView)
        }
        // Setting the button's image, as above, also makes AppKit show it again.
        if button.imagePosition != .noImage { button.imagePosition = .noImage }
        menuLogo?.image = mark
        menuLogo?.frame = NSRect(
          x: 6, y: 0, width: mark.size.width, height: button.bounds.height)
        let needed = width + mark.size.width + 15
        if changedSelection || needed > item.length || needed + 40 < item.length {
          item.length = ceil(needed / 16) * 16
          compactView.frame = NSRect(
            x: mark.size.width + 9, y: 0, width: item.length - mark.size.width - 12,
            height: button.bounds.height)
        }
        compactView.render()
      } else {
        if compactView.superview != nil {
          compactView.removeFromSuperview()
          menuLogo?.removeFromSuperview()
          menuLogo = nil
          item.length = NSStatusItem.variableLength
        }
        button.imagePosition = title.isEmpty ? .imageOnly : .imageLeading
        button.title = title.isEmpty ? "" : " " + title
      }
    }
    lastLabel = readings
    button.setAccessibilityLabel(readings.description)
    button.toolTip = readings.description
  }
  @objc func toggle() {
    guard let button = item.button else { return }
    if panel.isShown {
      panel.close()
      return
    }
    if panel.contentViewController == nil {
      let host = NSHostingController(rootView: Panel(model: monitor))
      host.sizingOptions = [.preferredContentSize, .intrinsicContentSize]
      panel.contentViewController = host
    }
    monitor.visible = true
    monitor.dark = false
    monitor.refresh()
    panel.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    panel.contentViewController?.view.window?.makeKey()
  }
  func popoverDidClose(_ notification: Notification) {
    guard let closed = notification.object as? NSPopover, closed === currentPanel else { return }
    closed.contentViewController = nil
    currentPanel = nil
    monitor.visible = false
    monitor.settings = false
    monitor.settingsSection = .metrics
    if monitor.selection != nil { monitor.selection = nil } else { monitor.refresh() }
  }
}
