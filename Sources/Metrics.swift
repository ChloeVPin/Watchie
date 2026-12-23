import Foundation

enum Metric: String, CaseIterable, Identifiable {
  case cpu = "CPU"
  case memory = "Memory"
  case disk = "Storage"
  case network = "Network"
  case battery = "Battery"
  case gpu = "GPU"
  case thermal = "Thermal"
  case temperature = "Temperature"
  case fans = "Fans"
  case io = "Disk I/O"
  var id: String { rawValue }
  var name: String {
    switch self {
    case .temperature: String(localized: "Temperature")
    case .fans: String(localized: "Fans")
    case .io: String(localized: "Disk I/O")
    case .cpu: String(localized: "CPU")
    case .memory: String(localized: "Memory")
    case .disk: String(localized: "Storage")
    case .network: String(localized: "Network")
    case .battery: String(localized: "Battery")
    case .gpu: String(localized: "GPU")
    case .thermal: String(localized: "Thermal")
    }
  }
  var symbol: String {
    switch self {
    case .temperature: "thermometer.variable"
    case .fans: "fanblades"
    case .io: "arrow.left.arrow.right"
    case .cpu: "cpu"
    case .memory: "memorychip"
    case .disk: "internaldrive"
    case .network: "arrow.up.arrow.down"
    case .battery: "battery.75"
    case .gpu: "square.3.layers.3d"
    case .thermal: "thermometer.medium"
    }
  }
  var definition: String {
    switch self {
    case .temperature:
      "Highest CPU, GPU or battery probe. Each component shows its warmest readable sensor. Without a CPU sensor, Watchie shows no overall temperature."
    case .fans:
      "Highest current fan speed in revolutions per minute. A stopped fan can report zero. Watchie never changes fan speeds."
    case .io:
      "Combined reads and writes across physical drives. Cached file operations may not reach the drive. Virtual disks are excluded."
    case .cpu:
      "Share of processor time spent working across all cores. Process percentages use one core as 100%."
    case .memory:
      "Active, wired and compressed pages as a share of physical RAM. This estimate excludes inactive pages. Process sizes include shared memory."
    case .disk:
      "Used space on the startup data volume. Purgeable files and snapshots can affect available space."
    case .network:
      "Total download and upload per second across active en interfaces. Local traffic counts too."
    case .battery: "Remaining charge relative to the current full capacity of the internal battery."
    case .gpu:
      "Device utilization reported by the first compatible graphics driver. Some Macs omit this counter."
    case .thermal:
      "System thermal pressure, from nominal to critical. macOS reports a level instead of a temperature."
    }
  }
  func display(_ value: Double) -> String {
    switch self {
    case .temperature: value.formatted(.number.precision(.fractionLength(0))) + " °C"
    case .fans: value.formatted(.number.precision(.fractionLength(0))) + " RPM"
    case .io, .network: bytes(value) + "/s"
    case .thermal: ["Nominal", "Fair", "Serious", "Critical"][Int(value.clamped(to: 0...3))]
    default: (value / 100).formatted(.percent.precision(.fractionLength(0)))
    }
  }
}
extension Double {
  func clamped(to bounds: ClosedRange<Double>) -> Double {
    min(bounds.upperBound, max(bounds.lowerBound, self))
  }
}
func bytes(_ value: Double) -> String {
  guard value.isFinite, value >= 0, value < Double(Int64.max) else { return "—" }
  let formatter = ByteCountFormatter()
  formatter.countStyle = .decimal
  formatter.allowsNonnumericFormatting = false
  return formatter.string(fromByteCount: Int64(value))
}
struct Reading {
  static let pending = Reading(pending: true)
  let isPending: Bool
  let value: Double?
  let note: String
  let breakdown: [SensorValue]
  // This Mac has no such hardware, so there is nothing to wait for or show.
  let absent: Bool
  init(
    _ value: Double? = nil, _ note: String = "Unavailable", breakdown: [SensorValue] = [],
    pending: Bool = false, absent: Bool = false
  ) {
    isPending = pending
    self.absent = absent
    self.breakdown = breakdown
    self.value = value.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
    self.note = note
  }
}
struct Pair {
  let a, b: UInt64
  func change(from last: Self?) -> (Double, Double)? {
    guard let last, a >= last.a, b >= last.b else { return nil }
    return (Double(a - last.a), Double(b - last.b))
  }
  func usage(from last: Self?) -> Double? {
    guard let (busy, idle) = change(from: last), busy + idle > 0 else { return nil }
    return 100 * busy / (busy + idle)
  }
}
struct Point {
  let time: Double
  let value: Double
}
struct History {
  private(set) var points: [Point] = []
  mutating func append(_ reading: Reading, at time: Double) {
    guard let value = reading.value else {
      points = []
      return
    }
    guard time.isFinite else { return }
    if let last = points.last, time <= last.time { points.removeAll() }
    points.append(Point(time: time, value: value))
    if points.count > 60 { points.removeFirst() }
  }
}
struct ProcessRow {
  let pid: Int32
  let name: String
  let value: Double
}
struct Sample {
  var readings: [Metric: Reading] = [:]
  var processes: [ProcessRow] = []
  var processState: String?
  // macOS refused at least one process, as it does for everything the system runs.
  var restricted = false
  var detail: Metric?
  // Process CPU needs two counts, so the first sample has no rows yet.
  var warming: Bool { detail == .cpu && processes.isEmpty && processState == nil }
}
struct FeaturedMetrics: Equatable {
  enum Side: String, CaseIterable {
    case left = "Left"
    case right = "Right"
  }
  private(set) var left: Metric
  private(set) var right: Metric
  init(saved: [String]? = nil) {
    guard let saved, saved.count == 2, let first = Metric(rawValue: saved[0]),
      let second = Metric(rawValue: saved[1]), first != second
    else {
      left = .cpu
      right = .memory
      return
    }
    left = first
    right = second
  }
  var ordered: [Metric] { [left, right] }
  subscript(side: Side) -> Metric {
    get { side == .left ? left : right }
    set {
      if self[side] == newValue { return }
      if newValue == left || newValue == right {
        swap(&left, &right)
      } else if side == .left {
        left = newValue
      } else {
        right = newValue
      }
    }
  }
}

struct Preferences {
  static func enabled(_ hidden: String) -> [Metric] {
    let names = hidden.split(separator: ",").map {
      $0 == "RAM" ? "Memory" : $0 == "Disk" ? "Storage" : String($0)
    }
    let result = Metric.allCases.filter { !names.contains($0.rawValue) }
    return result.isEmpty ? [.cpu] : result
  }
  static func label(_ saved: String, hidden: String) -> String {
    let name =
      saved == "RAM" ? Metric.memory.rawValue : saved == "Disk" ? Metric.disk.rawValue : saved
    return enabled(hidden).contains { $0.rawValue == name } ? name : ""
  }
  static func menu(_ saved: String?, legacy: String?, hidden: String) -> [Metric] {
    var result: [Metric] = []
    for name in (saved ?? legacy ?? "").split(separator: ",") {
      if let m = Metric(rawValue: label(String(name), hidden: hidden)), !result.contains(m) {
        result.append(m)
      }
    }
    return result
  }
  static func interval(_ value: Int) -> Int { [1, 2, 5, 10].contains(value) ? value : 2 }

  static let firstDomain = "local.watchie.monitor"
  // macOS files settings under the bundle ID, which changed after 0.1.0. Copy them on the first
  // launch and leave the old ones alone, so 0.1.0 still opens as it was. True on that launch only.
  static func carryOver(from old: String, to new: String) -> Bool {
    let defaults = UserDefaults.standard
    var settings = defaults.persistentDomain(forName: new) ?? [:]
    guard settings["carriedOver"] == nil else { return false }
    settings.merge(defaults.persistentDomain(forName: old) ?? [:]) { current, _ in current }
    settings["carriedOver"] = true
    defaults.setPersistentDomain(settings, forName: new)
    return true
  }
}

extension Metric {
  func icon(for value: Double?) -> String {
    guard let value else { return symbol }
    switch self {
    case .battery: return "battery.\(Int((value.clamped(to:0...100)/25).rounded())*25)percent"
    case .thermal: return value < 1 ? "thermometer.low" : value > 1 ? "thermometer.high" : symbol
    default: return symbol
    }
  }
}

extension Dictionary where Key == String, Value == Pair {
  func transfer(from previous: Self?) -> (Double, Double)? {
    guard let previous, keys == previous.keys, !isEmpty else { return nil }
    var incoming = 0.0
    var outgoing = 0.0
    for (interface, counter) in self {
      guard let (down, up) = counter.change(from: previous[interface]) else { return nil }
      incoming += down
      outgoing += up
    }
    return (incoming, outgoing)
  }
}

extension Metric {
  func ceiling(_ points: [Point]) -> Double {
    switch self {
    case .io, .network, .fans: return max(1, points.map(\.value).max() ?? 1)
    case .thermal: return 3
    case .temperature: return max(100, points.map(\.value).max() ?? 100)
    default: return 100
    }
  }
  var shortName: String {
    switch self {
    case .cpu, .gpu: rawValue
    case .memory: "RAM"
    case .disk: "Disk"
    case .network: "Net"
    case .battery: "Bat"
    case .temperature: "Temp"
    case .fans: "Fan"
    case .io: "I/O"
    case .thermal: "Heat"
    }
  }
}

struct MenuReadings: Equatable {
  let title: String
  let description: String
  let awake: Bool
  init(metrics: [Metric], sample: Sample, stale: Bool = false, awake: Bool = false) {
    self.awake = awake
    var short: [String] = []
    var full = awake ? ["Watchie", "Keep Awake is on"] : ["Watchie"]
    for metric in metrics {
      let reading = sample.readings[metric]
      let value = stale ? nil : reading?.value.map(metric.display)
      let text = value ?? "—"
      if metric == .io, value != nil, let reading, reading.breakdown.count == 2 {
        short.append(reading.note)
      } else {
        short.append(metrics.count == 1 ? text : metric.shortName + " " + text)
      }
      let detail =
        stale ? "Stale" : (reading?.isPending ?? true) ? text : value ?? reading?.note ?? text
      if metric == .io, value != nil, let reading {
        full.append(
          metric.name + " " + detail + ", "
            + reading.breakdown.map { $0.name + " " + metric.display($0.value) }.joined(
              separator: ", "))
      } else {
        full.append(metric.name + " " + detail)
      }
    }
    if short.count > 3 {
      let split = (short.count + 1) / 2
      title =
        short.prefix(split).joined(separator: "  ") + "\n"
        + short.dropFirst(split).joined(separator: "  ")
    } else {
      title = short.joined(separator: "  ")
    }
    description = full.joined(separator: ", ")
  }
}
