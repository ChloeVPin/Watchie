import Foundation
import IOKit

struct SensorValue: Sendable {
  let name: String
  let value: Double
}

// AppleSMC user-client ABI. Only metadata (9) and read (5) operations are issued.
final class SensorController {
  private var absent = Set<String>()
  private var requests: [String: Data] = [:]
  private(set) var disconnected = false
  private var port: io_connect_t = 0
  init?() {
    let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
    guard service != 0 else { return nil }
    defer { IOObjectRelease(service) }
    guard IOServiceOpen(service, mach_task_self_, 0, &port) == KERN_SUCCESS else { return nil }
  }
  deinit { if port != 0 { IOServiceClose(port) } }
  func read(_ key: String) -> Double? {
    guard key.utf8.count == 4, !absent.contains(key) else { return nil }
    let cached = requests[key]
    var request = cached ?? Data(count: 80)
    if cached == nil { request.replaceSubrange(0..<4, with: key.utf8.reversed()) }
    for command: UInt8 in [9, 5] {
      if command == 9 && cached != nil { continue }
      request[42] = command
      var output = Data(count: 80)
      var size = output.count
      let status = request.withUnsafeBytes { input in
        output.withUnsafeMutableBytes { raw in
          IOConnectCallStructMethod(port, 2, input.baseAddress, 80, raw.baseAddress, &size)
        }
      }
      guard status == KERN_SUCCESS else {
        disconnected = true
        return nil
      }
      // 0x84 is an unknown SMC key. Retry discovery when the controller reconnects.
      if size == 80 && command == 9 && output[40] == 0x84 { absent.insert(key) }
      guard size == 80, output[40] == 0 else {
        requests[key] = nil
        return nil
      }
      if command == 9 {
        request[28..<40] = output[28..<40]
        requests[key] = request
      } else {
        let type = String(decoding: request[32..<36].reversed(), as: UTF8.self)
        let count = Int(request[28])
        guard (1...4).contains(count) else { return nil }
        return Hardware.decode(type, Array(output[48..<(48 + count)]))
      }
    }
    return nil
  }
}

// Every chip generation names its temperature sensors differently, and a key can mean another part
// on the next chip. The key names come from the sensor table in Stats 3.1.4 (MIT License):
// https://github.com/exelban/stats/blob/v3.1.4/Modules/Sensors/values.swift
enum Chip: Equatable {
  case apple(Int)
  case intel
  case unknown(String)
  init(name: String) {
    if name.hasPrefix("Apple M"), let generation = Int(name.dropFirst(7).prefix(while: \.isNumber))
    {
      self = .apple(generation)
    } else {
      self = name.contains("Intel") ? .intel : .unknown(name)
    }
  }
  static let current: Chip = {
    let name = Hardware.system("machdep.cpu.brand_string") ?? ""
    // Rosetta hides the real chip behind the name VirtualApple. The graphics driver still has it.
    return Chip(name: name.hasPrefix("VirtualApple") ? Hardware.graphicsName() ?? name : name)
  }()
  var probes: (cpu: [String], gpu: [String]) {
    func keys(_ list: String) -> [String] { list.split(separator: " ").map(String.init) }
    switch self {
    case .apple(1):
      return (
        keys("Tp01 Tp05 Tp09 Tp0D Tp0H Tp0L Tp0P Tp0T Tp0X Tp0b"), keys("Tg05 Tg0D Tg0L Tg0T")
      )
    case .apple(2):
      return (
        keys("Tp01 Tp05 Tp09 Tp0D Tp0X Tp0b Tp0f Tp0j Tp1h Tp1l Tp1p Tp1t"), keys("Tg0f Tg0j")
      )
    case .apple(3):
      return (
        keys("Te05 Te0L Te0P Te0S Tf04 Tf09 Tf0A Tf0B Tf0D Tf0E Tf44 Tf49 Tf4A Tf4B Tf4D Tf4E"),
        keys("Tf14 Tf18 Tf19 Tf1A Tf24 Tf28 Tf29 Tf2A")
      )
    case .apple(4):
      // Tg0G and Tg0H are on the M4, Tg1U and Tg1k on the M4 Pro and M4 Max.
      return (
        keys("Te05 Te09 Te0H Te0S Tp01 Tp05 Tp09 Tp0D Tp0V Tp0Y Tp0b Tp0e"),
        keys("Tg0G Tg0H Tg0K Tg0L Tg0d Tg0e Tg0j Tg0k Tg1U Tg1k")
      )
    case .apple(5):
      return (
        keys(
          "Tp00 Tp04 Tp08 Tp0C Tp0G Tp0K Tp0O Tp0R Tp0U Tp0X Tp0a Tp0d Tp0g Tp0j Tp0m Tp0p Tp0u Tp0y"
        ), keys("Tg0U Tg0X Tg0d Tg0g Tg0j Tg1Y Tg1c Tg1g")
      )
    case .apple(6):
      return (
        keys(
          "Te07 Te08 Te09 Te0c Te0h Te0i Tp05 Tp07 Tp09 Tp0E Tp0G Tp0I Tp0L Tp0b Tp0d Tp0g Tp0j Tp0m"
        ), keys("Tg07 Tg09 Tg0a Tg0b Tg0c Tg0d Tg1c Tg1d Tg1e Tg1f Tg1g Tg1h")
      )
    case .intel:
      let cores = (0...9).flatMap { ["TC\($0)C", "TC\($0)c"] }
      return (keys("TC0D TC0E TC0F TC0P TCAD") + cores, keys("TCGC TG0D TG0P TGDD"))
    case .apple, .unknown: return ([], [])
    }
  }
  // Shown in place of a temperature when no CPU sensor answers.
  var missing: String {
    switch self {
    case .apple(let generation) where probes.cpu.isEmpty: "No sensor list for Apple M\(generation)"
    case .unknown(let name) where !name.isEmpty: "No sensor list for \(name)"
    default: "CPU sensors unavailable"
    }
  }
}

enum Hardware {
  static func system(_ name: String) -> String? {
    var length = 0
    guard sysctlbyname(name, nil, &length, nil, 0) == 0, length > 0 else { return nil }
    var text = [UInt8](repeating: 0, count: length)
    guard sysctlbyname(name, &text, &length, nil, 0) == 0 else { return nil }
    return String(decoding: text.prefix(while: { $0 != 0 }), as: UTF8.self)
  }
  static func graphicsName() -> String? {
    var list: io_iterator_t = 0
    guard
      IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &list)
        == KERN_SUCCESS
    else { return nil }
    defer { IOObjectRelease(list) }
    while true {
      let entry = IOIteratorNext(list)
      guard entry != 0 else { return nil }
      defer { IOObjectRelease(entry) }
      if let name = IORegistryEntryCreateCFProperty(
        entry, "model" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String
      {
        return name
      }
    }
  }
  static let fanless = [
    "MacBookAir10,1", "Mac14,2", "Mac14,15", "Mac15,12", "Mac15,13", "Mac16,12", "Mac16,13",
  ].contains(system("hw.model") ?? "")
  static func decode(_ type: String, _ bytes: [UInt8]) -> Double? {
    let value: Double
    switch (type, bytes.count) {
    case ("flt ", 4): value = Double(bytes.withUnsafeBytes { $0.loadUnaligned(as: Float.self) })
    case ("sp78", 2): value = Double(Int8(bitPattern: bytes[0])) + Double(bytes[1]) / 256
    case ("fpe2", 2): value = Double(Int(bytes[0]) * 256 + Int(bytes[1])) / 4
    case ("ui8 ", 1): value = Double(bytes[0])
    case ("ui16", 2): value = Double(Int(bytes[0]) * 256 + Int(bytes[1]))
    default: return nil
    }
    return value.isFinite ? value : nil
  }
  static func fanValues(read: (String) -> Double?) -> [SensorValue] {
    guard let count = read("FNum"), (1...10).contains(count) else { return [] }
    return (0..<Int(count)).compactMap { i in
      guard let rpm = read("F\(i)Ac"), (0...30000).contains(rpm) else { return nil }
      return SensorValue(name: "Fan \(i+1)", value: rpm)
    }
  }
  static func fans(read: (String) -> Double?) -> Reading {
    let sensors = fanless ? [] : fanValues(read: read)
    guard let peak = sensors.max(by: { $0.value < $1.value }) else {
      return Reading(nil, fanless ? "Fanless Mac" : "Fan sensors unavailable", absent: fanless)
    }
    return Reading(peak.value, peak.name + " · highest", breakdown: sensors)
  }
  static func temperature(_ chip: Chip, read: (String) -> Double?) -> Reading {
    func peak(_ name: String, _ keys: [String]) -> SensorValue? {
      keys.compactMap(read).filter { (1...130).contains($0) }.max().map {
        SensorValue(name: name, value: $0)
      }
    }
    let probes = chip.probes
    let cpu = peak("CPU", probes.cpu)
    let sensors = [cpu, peak("GPU", probes.gpu), peak("Battery", ["TB0T"])].compactMap { $0 }
    // The battery stays cool while the CPU is hot, so without the CPU there is no honest peak.
    guard cpu != nil, let highest = sensors.max(by: { $0.value < $1.value }) else {
      return Reading(nil, chip.missing, breakdown: sensors)
    }
    return Reading(highest.value, highest.name + " · highest", breakdown: sensors)
  }
  static func drives() -> [String: Pair]? {
    var iterator: io_iterator_t = 0
    guard
      IOServiceGetMatchingServices(
        kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"), &iterator) == KERN_SUCCESS
    else { return nil }
    defer { IOObjectRelease(iterator) }
    var totals: [String: Pair] = [:]
    while true {
      let drive = IOIteratorNext(iterator)
      guard drive != 0 else { break }
      defer { IOObjectRelease(drive) }
      var parent: io_registry_entry_t = 0
      guard IORegistryEntryGetParentEntry(drive, kIOServicePlane, &parent) == KERN_SUCCESS else {
        continue
      }
      defer { IOObjectRelease(parent) }
      var id: UInt64 = 0
      guard
        let props = IORegistryEntryCreateCFProperty(
          parent, "Protocol Characteristics" as CFString, kCFAllocatorDefault, 0)?
          .takeRetainedValue() as? [String: Any],
        let bus = props["Physical Interconnect"] as? String, !bus.hasPrefix("Virtual"),
        IORegistryEntryGetRegistryEntryID(drive, &id) == KERN_SUCCESS,
        let stats = IORegistryEntryCreateCFProperty(
          drive, "Statistics" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
          as? [String: Any],
        let read = stats["Bytes (Read)"] as? NSNumber,
        let written = stats["Bytes (Write)"] as? NSNumber
      else { continue }
      totals[String(id)] = Pair(a: read.uint64Value, b: written.uint64Value)
    }
    return totals.isEmpty ? nil : totals
  }
}

struct DiskMeter {
  var last: [String: Pair]?
  var time: Double?
  mutating func measure(_ counters: [String: Pair]?, at now: Double) -> Reading {
    defer {
      last = counters
      time = now
    }
    guard let counters else { return Reading(nil, "No physical disk counters") }
    guard let time, now > time, let (read, write) = counters.transfer(from: last) else {
      return .pending
    }
    let r = read / (now - time)
    let w = write / (now - time)
    return Reading(
      r + w, "R \(bytes(r))/s   W \(bytes(w))/s",
      breakdown: [SensorValue(name: "Read", value: r), SensorValue(name: "Write", value: w)])
  }
}
