import Foundation

@main struct Checks {
  static func main() async throws {
    precondition(Hardware.decode("fpe2", [0x1f, 0x40]) == 2000)
    precondition(Hardware.decode("fpe2", [0, 0]) == 0)
    precondition(Hardware.decode("sp78", [40, 128]) == 40.5)
    precondition(Hardware.decode("flt ", [0, 0, 0, 0x42]) == 32)
    precondition(Hardware.decode("flt ", [0, 0, 0xc0, 0x7f]) == nil)
    precondition(Hardware.decode("ui8 ", [2]) == 2)
    precondition(Hardware.decode("fpe2", [0]) == nil)
    let fans = Hardware.fanValues { ["FNum": 4, "F0Ac": 0, "F1Ac": 2350, "F2Ac": -1][$0] }
    precondition(fans.map { $0.value } == [0, 2350] && fans.last?.name == "Fan 2")
    precondition(Hardware.fanValues { _ in nil }.isEmpty)
    temperatures()
    carryOver()
    var meter = DiskMeter()
    precondition(meter.measure(["a": Pair(a: 10, b: 20)], at: 1).value == nil)
    let speed = meter.measure(["a": Pair(a: 110, b: 220)], at: 3)
    precondition(speed.value == 150 && speed.breakdown.map { $0.value } == [50, 100])
    precondition(meter.measure(["a": Pair(a: 1, b: 1)], at: 4).value == nil)
    precondition(meter.measure(["b": Pair(a: 10, b: 20)], at: 5).value == nil)
    let original = Pair(a: 100, b: 70)
    precondition(Pair(a: 125, b: 145).usage(from: original) == 25)
    precondition(
      original.usage(from: original) == nil && original.change(from: Pair(a: 101, b: 1)) == nil)
    precondition(Reading(.nan, "").value == nil && Reading(-1, "").value == nil)
    precondition(
      Preferences.interval(0) == 2
        && Preferences.enabled("GPU,old").count == Metric.allCases.count - 1)
    precondition(
      Preferences.enabled(Metric.allCases.map(\.rawValue).joined(separator: ",")).count == 1)
    precondition(bytes(-1) == "—" && Metric.network.display(1000).hasSuffix("/s"))
    var history = History()
    for i in 0..<90 { history.append(Reading(5, ""), at: Double(i)) }
    precondition(history.points.count == 60 && history.points.first?.time == 30)
    history.append(Reading(), at: 90)
    precondition(history.points.isEmpty)
    let large: [String: Pair] = ["en0": Pair(a: 9_000_000_000, b: 8_000_000_000)]
    precondition(large.transfer(from: ["en0": original])?.0 == 8_999_999_900)
    let interfaces = ["en0": original, "en1": original]
    precondition(interfaces.transfer(from: ["en0": original]) == nil)
    precondition(
      interfaces.transfer(from: ["en0": Pair(a: 105, b: 70), "en1": Pair(a: 1, b: 1)]) == nil)
    precondition(interfaces.transfer(from: ["en0": Pair(a: 50, b: 20), "en1": original])?.0 == 50)
    precondition(Preferences.label("RAM", hidden: "") == "Memory")
    precondition(Preferences.label("Disk", hidden: "Storage") == "")
    precondition(!Preferences.enabled("RAM").contains(.memory))
    history.append(Reading(20, ""), at: 30)
    history.append(Reading(10, ""), at: 29)
    precondition(history.points.count == 1)
    for invalid in [[], ["CPU"], ["GPU", "GPU"], ["Other", "CPU"], ["CPU", "Memory", "GPU"]] {
      precondition(FeaturedMetrics(saved: invalid).ordered == [.cpu, .memory])
    }
    var count = 0
    for left in Metric.allCases {
      for right in Metric.allCases where right != left {
        var pair = FeaturedMetrics()
        pair[.left] = left
        pair[.right] = right
        precondition(pair.ordered == [left, right])
        precondition(FeaturedMetrics(saved: pair.ordered.map(\.rawValue)) == pair)
        pair[.left] = right
        precondition(pair.ordered == [right, left])
        pair[.right] = right
        precondition(pair.ordered == [left, right])
        count += 1
      }
    }
    print("Featured pairs", count)
    precondition(Preferences.menu(nil, legacy: "RAM", hidden: "") == [.memory])
    precondition(Preferences.menu("", legacy: "CPU", hidden: "").isEmpty)
    precondition(
      Preferences.menu("Disk,GPU,GPU,unknown,Network", legacy: nil, hidden: "GPU") == [
        .disk, .network,
      ])
    for mask in 0..<(1 << Metric.allCases.count) {
      let metrics = Metric.allCases.enumerated().filter { mask & (1 << $0.offset) != 0 }.map(
        \.element)
      let saved = metrics.map(\.rawValue).joined(separator: ",")
      precondition(Preferences.menu(saved, legacy: "CPU", hidden: "") == metrics)
      let missing = MenuReadings(metrics: metrics, sample: Sample())
      precondition(missing.title.filter { $0 == "—" }.count == metrics.count)
      precondition(missing.title.contains("\n") == (metrics.count > 3))
    }
    let stale = MenuReadings(
      metrics: [.cpu], sample: Sample(readings: [.cpu: Reading(60)]), stale: true)
    precondition(stale.title == "—" && stale.description.contains("Stale"))
    print("Menu combinations", 1 << Metric.allCases.count)
    let collector = Collector()
    let first = await collector.sample(Metric.allCases, detail: .cpu)
    for m in [Metric.cpu, .io, .network] {
      if first.readings[m]?.isPending == true { precondition(first.readings[m]?.value == nil) }
    }
    precondition(first.readings[.cpu]?.isPending == true)
    precondition(!Reading(nil, "Fanless Mac").isPending)
    precondition(!Reading(0).isPending && !Reading().isPending)
    precondition(first.readings[.cpu]?.value == nil)
    try await Task.sleep(for: .seconds(1))
    let live = await collector.sample(Metric.allCases, detail: .cpu)
    for metric in Metric.allCases {
      let r = live.readings[metric] ?? Reading()
      print(metric.rawValue, r.value.map(metric.display) ?? r.note)
    }
    print("Live probes", Chip.current, live.readings[.temperature]?.breakdown ?? [])
    precondition(live.restricted && memoryMatchesKernel(live.readings[.memory]))
    if Hardware.fanless {
      precondition(
        live.readings[.fans]?.note == "Fanless Mac" && live.readings[.fans]?.value == nil)
    }
    precondition(!live.processes.isEmpty && live.processes.count <= 5)
    precondition(live.processes.map(\.value) == live.processes.map(\.value).sorted(by: >))
    let memory = await collector.sample([.memory], detail: .memory)
    precondition(!memory.processes.isEmpty && memory.processes.allSatisfy { $0.value >= 0 })
    precondition(live.readings[.cpu]?.value != nil && live.readings[.memory]?.value != nil)
    await collector.reset()
    let wake = await collector.sample([.cpu, .network], detail: nil)
    precondition(wake.readings[.cpu]?.value == nil && wake.readings[.network]?.value == nil)
    print("Checks passed")
  }
  // One made-up Mac per generation. The decoy is a hotter key that belongs to another chip.
  static func temperatures() {
    typealias Probes = [String: Double]
    let macs: [(name: String, chip: Chip, keys: Int, cpu: Probes, gpu: Probes, decoy: String)] = [
      ("Apple M1 Pro", .apple(1), 10, ["Tp09": 52, "Tp0T": 88.5], ["Tg05": 61], "Tf4E"),
      ("Apple M2", .apple(2), 12, ["Tp1h": 47, "Tp0j": 88.5], ["Tg0f": 61], "Te05"),
      ("Apple M3 Max", .apple(3), 16, ["Te05": 47, "Tf4E": 88.5], ["Tf14": 61], "Tp01"),
      ("Apple M4", .apple(4), 12, ["Te0S": 47, "Tp0e": 88.5], ["Tg0G": 61], "Tf04"),
      ("Apple M4 Max", .apple(4), 12, ["Te05": 47, "Tp0V": 88.5], ["Tg1U": 61], "Tf04"),
      ("Apple M5", .apple(5), 18, ["Tp00": 47, "Tp0y": 88.5], ["Tg0U": 61], "Te05"),
      ("Apple M6 Pro", .apple(6), 18, ["Te07": 47, "Tp0m": 88.5], ["Tg1e": 61], "Tp00"),
      (
        "Intel(R) Core(TM) i7-9750H CPU @ 2.60GHz", .intel, 25, ["TC0P": 47, "TC3C": 88.5],
        ["TG0D": 61], "Tp01"
      ),
    ]
    for mac in macs {
      let chip = Chip(name: mac.name)
      precondition(chip == mac.chip && chip.probes.cpu.count == mac.keys, mac.name)
      let keys = chip.probes.cpu + chip.probes.gpu
      precondition(Set(keys).count == keys.count && keys.allSatisfy { $0.utf8.count == 4 })
      let rest = mac.gpu.merging(["TB0T": 31, mac.decoy: 120]) { value, _ in value }
      let all = rest.merging(mac.cpu) { value, _ in value }
      let reading = Hardware.temperature(chip) { all[$0] }
      precondition(reading.value == 88.5 && reading.note == "CPU · highest", mac.name)
      precondition(reading.breakdown.map(\.name) == ["CPU", "GPU", "Battery"])
      precondition(reading.breakdown.map(\.value) == [88.5, 61, 31])
      let blind = Hardware.temperature(chip) { rest[$0] }
      precondition(blind.value == nil && blind.note == "CPU sensors unavailable", mac.name)
      precondition(blind.breakdown.map(\.value) == [61, 31])
      print("Temperature fixture", mac.name, reading.value ?? 0)
    }
    for name in ["Apple M7", "Apple A18 Pro"] {
      let later = Hardware.temperature(Chip(name: name)) { ["TB0T": 31, "Tp01": 88.5][$0] }
      precondition(later.value == nil && later.note == "No sensor list for " + name)
    }
    precondition(
      Hardware.temperature(Chip(name: "")) { _ in nil }.note == "CPU sensors unavailable")
  }
  // Uses two made-up domains, never the ones Watchie saves to.
  static func carryOver() {
    let defaults = UserDefaults.standard
    let old = "watchie.test.old"
    let new = "watchie.test.new"
    func clear() { for name in [old, new] { defaults.removePersistentDomain(forName: name) } }
    clear()
    defer { clear() }
    defaults.setPersistentDomain(
      [
        "theme": "Dark", "rate": 5, "hidden": "Fans", "menuMetrics": "CPU,Memory",
        "transparency": 0.4, "featuredMetrics": ["GPU", "CPU"], "thresholds": ["CPU": 85.0],
      ], forName: old)
    defaults.setPersistentDomain(["rate": 1], forName: new)
    precondition(Preferences.carryOver(from: old, to: new))
    var moved = defaults.persistentDomain(forName: new) ?? [:]
    precondition(moved["theme"] as? String == "Dark" && moved["hidden"] as? String == "Fans")
    precondition(moved["menuMetrics"] as? String == "CPU,Memory")
    precondition(moved["transparency"] as? Double == 0.4 && moved["rate"] as? Int == 1)
    precondition(moved["featuredMetrics"] as? [String] == ["GPU", "CPU"])
    precondition(moved["thresholds"] as? [String: Double] == ["CPU": 85])
    precondition(defaults.persistentDomain(forName: old)?.count == 7)
    // A setting removed later must not come back from the old domain.
    moved["hidden"] = nil
    defaults.setPersistentDomain(moved, forName: new)
    precondition(!Preferences.carryOver(from: old, to: new))
    precondition(defaults.persistentDomain(forName: new)?["hidden"] == nil)
    clear()
    precondition(Preferences.carryOver(from: old, to: new))
    precondition(!Preferences.carryOver(from: old, to: new))
    print("Settings carry over")
  }
  static func memoryMatchesKernel(_ reading: Reading?) -> Bool {
    // vm_stat prints the kernel's page size, also when this check runs under Rosetta.
    let tool = Process()
    let pipe = Pipe()
    tool.executableURL = URL(filePath: "/usr/bin/vm_stat")
    tool.standardOutput = pipe
    guard (try? tool.run()) != nil, let value = reading?.value else { return false }
    let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    func number(after label: String) -> Double {
      guard let range = text.range(of: label) else { return 0 }
      return Double(text[range.upperBound...].drop { !$0.isNumber }.prefix { $0.isNumber }) ?? 0
    }
    let pages =
      number(after: "Pages active") + number(after: "Pages wired down")
      + number(after: "Pages occupied by compressor")
    let expected =
      100 * pages * number(after: "page size of") / Double(ProcessInfo.processInfo.physicalMemory)
    print("Memory", value, "vm_stat", expected)
    return abs(value - expected) < 5
  }
}
