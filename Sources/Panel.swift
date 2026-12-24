import Charts
import ServiceManagement
import SwiftUI

extension Metric {
  func ink(in scheme: ColorScheme) -> Color {
    let dark = scheme == .dark
    switch self {
    case .temperature: return dark ? .pink : Color(red: 0.73, green: 0.15, blue: 0.27)
    case .fans: return dark ? .cyan : .indigo
    case .io: return Metric.disk.ink(in: scheme)
    case .cpu: return dark ? .mint : Color(red: 0, green: 0.42, blue: 0.42)
    case .memory:
      return dark
        ? Color(red: 0.40, green: 0.72, blue: 1) : Color(red: 0.06, green: 0.34, blue: 0.77)
    case .network: return dark ? .cyan : Color(red: 0, green: 0.41, blue: 0.56)
    case .disk:
      return dark
        ? Color(red: 0.69, green: 0.66, blue: 1) : Color(red: 0.34, green: 0.28, blue: 0.76)
    case .battery: return dark ? .green : Color(red: 0.04, green: 0.43, blue: 0.21)
    case .gpu:
      return dark
        ? Color(red: 0.86, green: 0.62, blue: 1) : Color(red: 0.54, green: 0.19, blue: 0.67)
    case .thermal: return dark ? .orange : Color(red: 0.67, green: 0.28, blue: 0.01)
    }
  }
}
struct Trace: View {
  let metric: Metric
  let points: [Point]
  var tint: Color?
  var width: CGFloat = 2
  @Environment(\.colorScheme) var scheme
  @Environment(\.colorSchemeContrast) var contrast
  var body: some View {
    Canvas { context, size in
      guard let first = points.first, let last = points.last, last.time > first.time else { return }
      let ceiling = metric.ceiling(points)
      let ink = tint ?? metric.ink(in: scheme)
      var line = Path()
      for p in points {
        let x = size.width * (p.time - first.time) / (last.time - first.time)
        let inset: CGFloat = metric == .thermal ? 9 : 2
        let y = (size.height - inset * 2) * (1 - (p.value / ceiling).clamped(to: 0...1)) + inset
        if line.isEmpty {
          line.move(to: CGPoint(x: x, y: y))
        } else {
          if metric == .thermal, let last = line.currentPoint {
            line.addLine(to: CGPoint(x: x, y: last.y))
          }
          line.addLine(to: CGPoint(x: x, y: y))
        }
      }
      var area = line
      area.addLine(to: CGPoint(x: size.width, y: size.height))
      area.addLine(to: CGPoint(x: 0, y: size.height))
      area.closeSubpath()
      context.fill(
        area,
        with: .linearGradient(
          Gradient(colors: [ink.opacity(tint == nil ? 0.32 : 0.12), ink.opacity(0.03)]),
          startPoint: CGPoint(x: 0, y: line.boundingRect.minY),
          endPoint: CGPoint(x: 0, y: size.height)))
      context.stroke(
        line, with: .color(contrast == .increased ? .primary : ink),
        style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }.accessibilityHidden(true)
  }
}
struct MetricChart: View {
  let metric: Metric
  let points: [Point]
  @State private var selected: Double?
  @Environment(\.colorScheme) var scheme
  @Environment(\.colorSchemeContrast) var contrast
  var body: some View {
    let ink: Color = contrast == .increased ? .primary : metric.ink(in: scheme)
    let ceiling = metric.ceiling(points)
    let nearest = selected.flatMap { x in points.min { abs($0.time - x) < abs($1.time - x) } }
    Chart {
      ForEach(points, id: \.time) { p in
        AreaMark(
          x: .value("Time", Date(timeIntervalSinceReferenceDate: p.time)),
          y: .value("Reading", p.value)
        )
        .interpolationMethod(metric == .thermal ? .stepEnd : .linear)
        .foregroundStyle(
          LinearGradient(
            colors: [ink.opacity(0.22), ink.opacity(0.02)], startPoint: .top, endPoint: .bottom))
        LineMark(
          x: .value("Time", Date(timeIntervalSinceReferenceDate: p.time)),
          y: .value("Reading", p.value)
        )
        .interpolationMethod(metric == .thermal ? .stepEnd : .linear)
        .foregroundStyle(ink).lineStyle(StrokeStyle(lineWidth: 2, lineJoin: .round))
        .accessibilityValue(metric.display(p.value))
      }
      if let p = nearest {
        RuleMark(x: .value("Time", Date(timeIntervalSinceReferenceDate: p.time))).foregroundStyle(
          .secondary)
        PointMark(
          x: .value("Time", Date(timeIntervalSinceReferenceDate: p.time)),
          y: .value("Reading", p.value)
        ).foregroundStyle(ink)
          .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .disabled))
        {
          Text(metric.display(p.value)).font(.caption.bold()).padding(4).background(
            .regularMaterial, in: .capsule)
        }
      }
    }
    .chartYScale(domain: 0...ceiling)
    .chartXAxis(.hidden)
    .chartYAxis {
      AxisMarks(
        position: .trailing,
        values: metric == .thermal ? [0.0, 1, 2, 3] : [0, ceiling / 2, ceiling]
      ) { axis in
        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 3]))
        AxisValueLabel {
          if let y = axis.as(Double.self) {
            Text(metric.display(y)).font(.caption2).monospacedDigit()
          }
        }
      }
    }
    .chartXSelection(
      value: Binding<Date?>(
        get: { selected.map { Date(timeIntervalSinceReferenceDate: $0) } },
        set: { selected = $0?.timeIntervalSinceReferenceDate })
    )
    .frame(height: 104).padding(.vertical, 5)
    .accessibilityLabel("\(metric.rawValue) history")
  }
}

private struct Skeleton: View {
  let width: CGFloat?
  let height: CGFloat
  @Environment(\.colorSchemeContrast) var contrast
  init(_ width: CGFloat?, _ height: CGFloat) {
    self.width = width
    self.height = height
  }
  var body: some View {
    RoundedRectangle(cornerRadius: min(7, height / 2), style: .continuous)
      .fill(.primary.opacity(contrast == .increased ? 0.22 : 0.09))
      .frame(width: width, height: height).accessibilityHidden(true)
  }
}

private struct OverviewItem: View {
  let metric: Metric
  let reading: Reading
  let points: [Point]
  let note: String
  let featured: Bool
  let pastLimit: Bool
  let action: () -> Void
  @State private var hovered = false
  @Environment(\.colorScheme) var scheme
  @Environment(\.colorSchemeContrast) var contrast
  private var value: String { reading.value.map(metric.display) ?? "—" }
  // The cards have a colour each. In the rows colour means one thing: past the limit you set.
  private var color: Color {
    if pastLimit && !featured { return warning }
    return contrast == .increased ? .primary : featured ? metric.ink(in: scheme) : .primary.opacity(0.7)
  }
  private var warning: Color { Metric.thermal.ink(in: scheme) }
  private var spoken: String {
    if reading.isPending { return "Loading" }
    return value + ", " + note + (pastLimit ? ", past your alert limit" : "")
  }
  var body: some View {
    Button(action: action) {
      if featured {
        VStack(alignment: .leading, spacing: 4) {
          Label(metric.name, systemImage: metric.icon(for: reading.value)).font(
            .body.weight(.semibold)
          )
          .foregroundStyle(color)
          if reading.isPending {
            Skeleton(76, 24).frame(height: 36)
            Skeleton(106, 9).frame(height: 13)
          } else {
            Text(value).font(.system(size: 30, weight: .semibold, design: .rounded))
              .monospacedDigit().foregroundStyle(pastLimit ? warning : .primary)
              .lineLimit(1).minimumScaleFactor(0.58).frame(height: 36, alignment: .leading)
            Text(note).font(.caption).foregroundStyle(.primary.opacity(0.72)).lineLimit(1)
              .minimumScaleFactor(0.8)
          }
          Group {
            if points.count < 2 && (reading.isPending || reading.value != nil) {
              Skeleton(nil, 44).padding(.horizontal, 14)
            } else {
              Trace(metric: metric, points: points)
            }
          }.frame(height: 66).padding(.horizontal, -14).padding(.bottom, -10)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(14)
          .background(color.opacity(hovered ? 0.13 : 0.065), in: RoundedRectangle(cornerRadius: 16))
          .clipShape(RoundedRectangle(cornerRadius: 16))
          .contentShape(Rectangle())
      } else {
        HStack(spacing: 12) {
          Image(systemName: metric.icon(for: reading.value)).font(.title3).symbolRenderingMode(
            .monochrome
          ).frame(width: 22).foregroundStyle(color)
          VStack(alignment: .leading, spacing: 2) {
            Text(metric.name).font(.body.weight(.medium))
            if reading.isPending {
              if metric != .gpu && metric != .thermal {
                Skeleton(metric == .io || metric == .network ? 117 : 82, 9).frame(height: 13)
              }
            } else if reading.value == nil
              || [.cpu, .memory, .disk, .network, .battery, .temperature, .fans, .io].contains(
                metric)
            {
              Text(note).font(.caption).foregroundStyle(.primary.opacity(0.72)).lineLimit(1)
                .minimumScaleFactor(0.85)
            }
          }
          Spacer(minLength: 4)
          let trace = [Metric.cpu, .memory, .network, .gpu, .temperature, .fans, .io].contains(
            metric)
          if trace && points.count < 2 && (reading.isPending || reading.value != nil) {
            Skeleton(58, 16)
          } else if trace {
            Trace(metric: metric, points: points, tint: color, width: 1.5).frame(
              width: 58, height: 24)
          } else if reading.isPending && (metric == .disk || metric == .battery) {
            Skeleton(58, 5)
          } else if let amount = reading.value, metric == .disk || metric == .battery {
            Capsule().fill(color.opacity(0.15)).overlay(alignment: .leading) {
              Capsule().fill(color).frame(width: 58 * (amount / 100).clamped(to: 0...1))
            }.frame(width: 58, height: 5).accessibilityHidden(true)
          }
          if reading.isPending {
            Skeleton(metric == .io || metric == .network ? 64 : 42, 12).frame(
              width: 82, alignment: .trailing)
          } else {
            Text(value).monospacedDigit().fontWeight(.medium).lineLimit(1).minimumScaleFactor(0.7)
              .foregroundStyle(pastLimit ? warning : .primary)
              .frame(width: 82, alignment: .trailing)
          }
        }.padding(.horizontal, 10).frame(height: 43).contentShape(Rectangle())
          .background(
            Color.primary.opacity(hovered ? 0.06 : 0), in: RoundedRectangle(cornerRadius: 11))
      }
    }.buttonStyle(.plain).onHover { hovered = $0 }
      .accessibilityLabel(metric.name).accessibilityValue(spoken)
      .help("Inspect \(metric.rawValue)")
  }
}

struct Panel: View {
  @Bindable var model: Monitor
  @Environment(\.accessibilityReduceTransparency) var solid
  @Environment(\.colorScheme) var system
  @Environment(\.colorSchemeContrast) var contrast
  private var appearance: ColorScheme {
    model.theme == "Dark" ? .dark : model.theme == "Light" ? .light : system
  }
  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 10) {
        if model.settings || model.selection != nil {
          Button("Back", systemImage: "chevron.backward") {
            model.back()
          }
          .labelStyle(.iconOnly).keyboardShortcut("[", modifiers: .command)
        } else {
          Image(nsImage: WatchieMark.image).renderingMode(.template)
            .resizable().scaledToFit().frame(width: 24)
            .foregroundStyle(Metric.cpu.ink(in: appearance)).accessibilityHidden(true)
        }
        Text(model.settings ? "Settings" : model.selection?.name ?? "Watchie").font(
          .title3.weight(.semibold))
        Spacer()
        if model.stale { Text("Stale").foregroundStyle(.primary.opacity(0.76)) }
        if !model.settings {
          AwakeMenu(model: model)
          Button("Settings", systemImage: "gearshape") {
            model.settingsSection = .metrics
            model.settings = true
            model.refresh()
          }.labelStyle(.iconOnly).keyboardShortcut(",", modifiers: .command).help("Settings")
        }
      }.buttonStyle(.borderless).controlSize(.large).foregroundStyle(.primary)
        .padding(.horizontal, 20).frame(height: 52)
      if model.settings || model.selection != nil { Divider() }
      if model.settings {
        PreferencesView(model: model, locked: solid || contrast == .increased)
      } else if let metric = model.selection {
        detail(metric)
      } else {
        let featured = model.topMetrics
        let other = model.rows
        VStack(spacing: 0) {
          if !featured.isEmpty {
            HStack(spacing: 10) {
              ForEach(featured) { metric in item(metric, featured: true) }
            }.padding(.bottom, other.isEmpty ? 0 : 10)
          }
          ForEach(other) { metric in item(metric, featured: false) }
        }.padding(.horizontal, 14).padding(.bottom, 10)
          .background {
            // Thermal keeps its shortcut while it shares a row.
            if model.sharesRow {
              Button("Thermal") { model.selection = .thermal }
                .keyboardShortcut("7", modifiers: .command).opacity(0).accessibilityHidden(true)
            }
          }
      }
      if !model.settings {
        Divider()
        HStack {
          if let time = model.history.values.compactMap({ $0.points.last?.time }).max() {
            Text(
              "Updated \(Date(timeIntervalSinceReferenceDate:time).formatted(.dateTime.hour().minute().second()))"
            ).font(.caption).monospacedDigit().foregroundStyle(.secondary)
          } else {
            if model.latest.readings.values.contains(where: { !$0.isPending })
              && !model.latest.readings.values.contains(where: { $0.isPending })
            {
              Text("No readings available").font(.caption).foregroundStyle(.secondary)
            } else {
              Skeleton(103, 9)
            }
          }
          Spacer()
          Button("Quit Watchie", systemImage: "power") { NSApp.terminate(nil) }.labelStyle(
            .iconOnly
          ).buttonStyle(.borderless).keyboardShortcut("q").help("Quit Watchie")
        }.padding(.horizontal, 20).frame(height: 38)
      }
    }.frame(width: 406)
      .background {
        Color(nsColor: .windowBackgroundColor).opacity(
          solid || contrast == .increased ? 1 : 1 - model.transparency)
      }
      .environment(\.colorScheme, appearance)
      .background {
        // Escape goes back one screen. Left to itself, the popover closes from anywhere.
        Button("Back") { model.back() }.keyboardShortcut(.cancelAction)
          .opacity(0).accessibilityHidden(true)
      }
  }
  private func item(_ metric: Metric, featured: Bool) -> some View {
    OverviewItem(
      metric: metric, reading: model.latest.readings[metric] ?? .pending,
      points: model.history[metric]?.points ?? [], note: model.note(metric), featured: featured,
      pastLimit: model.isPastLimit(metric)
    ) { model.selection = metric }
    .keyboardShortcut(
      KeyEquivalent(Character(String(((Metric.allCases.firstIndex(of: metric) ?? 0) + 1) % 10))),
      modifiers: .command)
  }
  func detail(_ m: Metric) -> some View {
    let reading = model.latest.readings[m] ?? .pending
    let points = model.history[m]?.points ?? []
    return VStack(alignment: .leading, spacing: 14) {
      if reading.isPending {
        HStack {
          Skeleton(96, 26)
          Spacer()
          Skeleton(113, 12)
        }.frame(height: 38)
          .accessibilityElement(children: .ignore).accessibilityLabel("Loading " + m.name)
      } else {
        ViewThatFits(in: .horizontal) {
          HStack(alignment: .firstTextBaseline) {
            Text(reading.value.map(m.display) ?? "—").font(
              .system(size: 32, weight: .medium, design: .default)
            ).monospacedDigit()
            Spacer()
            Text(reading.note).foregroundStyle(.primary.opacity(0.76))
          }
          VStack(alignment: .leading, spacing: 4) {
            Text(reading.value.map(m.display) ?? "—").font(.largeTitle).monospacedDigit()
            Text(reading.note).foregroundStyle(.secondary)
          }
        }
      }
      if let first = points.first, let last = points.last, points.count > 1 {
        MetricChart(metric: m, points: points)
        HStack {
          Text(
            "Last \(Duration.seconds(max(1,Int(last.time-first.time))).formatted(.units(allowed: [.minutes,.seconds],width:.abbreviated)))"
          )
          Spacer()
          if m != .thermal {
            Text("Avg \(m.display(points.reduce(0){$0+$1.value}/Double(points.count)))")
          }
          Text("Peak \(m.display(points.map(\.value).max() ?? 0))")
        }.font(.caption).foregroundStyle(.primary.opacity(0.76))
      } else if reading.value != nil || reading.isPending {
        Skeleton(nil, 104).padding(.vertical, 5)
        HStack {
          Skeleton(76, 9)
          Spacer()
          Skeleton(60, 9)
          Skeleton(60, 9)
        }.frame(height: 13)
      }
      if !reading.breakdown.isEmpty {
        Divider()
        ForEach(reading.breakdown, id: \.name) { probe in
          HStack {
            Text(probe.name)
            Spacer()
            Text(m.display(probe.value)).monospacedDigit()
          }.accessibilityElement(children: .combine)
        }
      }
      if m == .temperature, model.sharesRow, let level = model.latest.readings[.thermal]?.value {
        Divider()
        Button {
          model.selection = .thermal
        } label: {
          HStack {
            Text("Thermal pressure")
            Spacer()
            Text(Metric.thermal.display(level))
            Image(systemName: "chevron.forward").font(.caption).foregroundStyle(.secondary)
          }.contentShape(Rectangle())
        }.buttonStyle(.plain).help("Inspect Thermal")
      }
      if m == .cpu || m == .memory {
        Divider()
        HStack {
          Text("Top processes").font(.headline)
          Spacer()
          Text(m == .cpu ? "% of one core" : "Resident").font(.caption).foregroundStyle(
            .primary.opacity(0.76))
        }
        if model.latest.detail != m || model.latest.processes.isEmpty {
          if model.latest.detail == m, let state = model.latest.processState {
            Text(state).foregroundStyle(.primary.opacity(0.76))
          } else {
            ForEach(0..<5, id: \.self) { index in
              HStack {
                Skeleton(16, 16)
                Skeleton([118, 82, 142, 93, 107][index], 10)
                Spacer()
                Skeleton(m == .cpu ? 36 : 57, 10)
              }
            }
          }
        } else {
          ForEach(model.latest.processes, id: \.pid) { row in
            HStack {
              ProcessIcon(pid: row.pid).accessibilityHidden(true)
              Text(row.name).lineLimit(1)
              Spacer()
              Text(m == .cpu ? m.display(row.value) : bytes(row.value)).monospacedDigit()
            }.accessibilityElement(children: .combine)
          }
        }
        if model.latest.detail == m, model.latest.restricted {
          Text("System processes are not listed. macOS does not let Watchie read them.")
            .font(.caption).foregroundStyle(.primary.opacity(0.76))
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      Text(m.definition).font(.callout).foregroundStyle(.primary.opacity(0.76)).fixedSize(
        horizontal: false, vertical: true)
    }.padding(16)
  }
}
private struct ProcessIcon: View {
  let pid: Int32
  @State private var icon: NSImage?
  var body: some View {
    Group {
      if let icon {
        Image(nsImage: icon).resizable().scaledToFit()
      } else {
        Image(systemName: "gearshape.2").foregroundStyle(.primary.opacity(0.76))
      }
    }.frame(width: 16, height: 16).task(id: pid) {
      icon = pid > 5 ? NSRunningApplication(processIdentifier: pid)?.icon : nil
    }
  }
}

private struct AwakeMenu: View {
  let model: Monitor
  private var on: Bool { model.awake.active }
  var body: some View {
    Menu {
      if on {
        Section(
          model.awake.end.map { "On until \($0.formatted(date: .omitted, time: .shortened))" }
            ?? "On until stopped"
        ) {
          Text(model.awake.display ? "Mac and display awake" : "Mac awake")
          if !model.awake.display || model.awake.end != nil {
            Button("Keep Mac and Display Awake Until Stopped") { model.awake.start() }
          }
          Button("Stop Keep Awake") { model.awake.stop() }
        }
      } else {
        Section("Mac and display") {
          Button("Until stopped") { model.awake.start() }
        }
        Section("Mac only") {
          ForEach([15, 60, 240, 480], id: \.self) { minutes in
            Button(
              Duration.seconds(minutes * 60).formatted(
                .units(allowed: [.hours, .minutes], width: .wide))
            ) { model.awake.start(seconds: Double(minutes) * 60, display: false) }
          }
          Button("Until stopped (Mac only)") { model.awake.start(seconds: nil, display: false) }
        }
      }
      Divider()
      Button("More Options…") {
        model.settingsSection = .awake
        model.settings = true
        model.refresh()
      }
    } label: {
      Image(systemName: on ? "cup.and.saucer.fill" : "cup.and.saucer")
        .foregroundStyle(on ? Color.accentColor : Color.primary)
    }.menuStyle(.button).menuIndicator(.hidden).fixedSize()
      .help(on ? "Keep Awake is on" : "Keep Awake").accessibilityLabel(
        on ? "Keep Awake is on" : "Keep Awake")
  }
}

struct PreferencesView: View {
  @Bindable var model: Monitor
  let locked: Bool
  @State var login = SMAppService.mainApp.status
  @State var error = ""
  private static let column: CGFloat = 58
  var body: some View {
    VStack(spacing: 0) {
      Picker("Settings section", selection: $model.settingsSection) {
        Text("Metrics").tag(Monitor.SettingsSection.metrics)
        Text("Alerts").tag(Monitor.SettingsSection.alerts)
        Text("Awake").tag(Monitor.SettingsSection.awake)
        Text("General").tag(Monitor.SettingsSection.general)
      }.pickerStyle(.segmented).labelsHidden().padding(.horizontal, 20).padding(.top, 14)
      switch model.settingsSection {
      case .metrics: metrics
      case .alerts: AlertSettings(model: model)
      case .awake: AwakeSettings(session: model.awake)
      case .general: general
      }
    }
    .onReceive(
      NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
    ) { _ in
      login = SMAppService.mainApp.status
      Task { await model.alerts.update() }
    }
  }
  private var metrics: some View {
    Form {
      Section {
        ForEach(FeaturedMetrics.Side.allCases, id: \.self) { side in
          Picker(
            side.rawValue,
            selection: Binding(
              get: { model.featured[side] }, set: { model.feature($0, on: side) })
          ) {
            ForEach(model.available) { m in Label(m.name, systemImage: m.symbol).tag(m) }
          }
        }
      } header: {
        HStack {
          Text("Cards")
          Spacer()
          Button("Restore Defaults") { model.restoreFeatured() }
            .buttonStyle(.link).font(.caption)
            .disabled(model.topMetrics == [.cpu, .memory])
            .help("Show CPU on the left and Memory on the right")
        }
      }
      Section {
        ForEach(model.available) { m in
          HStack(spacing: 0) {
            Image(systemName: m.symbol).frame(width: 22).padding(.trailing, 6)
              .accessibilityHidden(true)
            Text(m.name)
            Spacer()
            Toggle(
              "Show \(m.name) in the panel",
              isOn: Binding(
                get: { model.metrics.contains(m) }, set: { model.setVisible(m, $0) })
            ).disabled(model.metrics == [m]).frame(width: Self.column)
            Toggle(
              "Show \(m.name) in the menu bar",
              isOn: Binding(
                get: { model.menuMetrics.contains(m) }, set: { model.pin(m, enabled: $0) })
            ).frame(width: Self.column)
          }.toggleStyle(.checkbox).labelsHidden()
        }
      } header: {
        HStack(spacing: 0) {
          Text("Readings")
          Spacer()
          Group {
            Text("Panel")
            Text("Menu bar")
          }.font(.caption).foregroundStyle(.secondary).frame(width: Self.column)
            .accessibilityHidden(true)
        }
      } footer: {
        HStack(alignment: .firstTextBaseline) {
          Text(
            model.menuMetrics.count > 3
              ? "macOS may hide a wide item when the menu bar is full."
              : "The menu bar keeps the order you pick them in.")
          Spacer()
          Button("Icon Only") { model.clearMenu() }.buttonStyle(.link)
            .disabled(model.menuMetrics.isEmpty).help("Take every reading out of the menu bar")
        }.font(.caption)
      }
    }.formStyle(.grouped).scrollContentBackground(.hidden).scrollDisabled(true)
      .fixedSize(horizontal: false, vertical: true)
  }
  private var general: some View {
    Form {
      Section {
        Picker("Refresh", selection: $model.rate) {
          ForEach([1, 2, 5, 10], id: \.self) {
            Text(Duration.seconds($0).formatted(.units(allowed: [.seconds], width: .wide))).tag($0)
          }
        }
        Picker("Appearance", selection: $model.theme) {
          ForEach(["System", "Light", "Dark"], id: \.self) { Text($0).tag($0) }
        }
        LabeledContent("Transparency") {
          if locked {
            Text("Set by Accessibility")
          } else {
            HStack(spacing: 10) {
              Slider(value: $model.transparency, in: 0...1).labelsHidden().frame(width: 130)
                .accessibilityLabel("Panel transparency")
              Text(model.transparency.formatted(.percent.precision(.fractionLength(0))))
                .monospacedDigit().frame(width: 38, alignment: .trailing)
            }
          }
        }
        Toggle(
          "Launch at login",
          isOn: Binding(
            get: { login == .enabled || login == .requiresApproval },
            set: { enabled in
              do {
                if enabled {
                  try SMAppService.mainApp.register()
                } else {
                  try SMAppService.mainApp.unregister()
                }
                error = ""
              } catch let reason { error = reason.localizedDescription }
              login = SMAppService.mainApp.status
            }))
        if login == .requiresApproval {
          Button("Review Login Items") { SMAppService.openSystemSettingsLoginItems() }
        }
        if !error.isEmpty { Text(error).font(.caption) }
      } footer: {
        if let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String {
          Text("Watchie \(version)").font(.caption)
        }
      }
    }.formStyle(.grouped).scrollContentBackground(.hidden).scrollDisabled(true)
      .fixedSize(horizontal: false, vertical: true)
  }
}
