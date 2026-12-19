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

enum Hardware {
  static let fanless: Bool = {
    var length = 0
    guard sysctlbyname("hw.model", nil, &length, nil, 0) == 0, length > 0 else { return false }
    var model = [UInt8](repeating: 0, count: length)
    guard sysctlbyname("hw.model", &model, &length, nil, 0) == 0 else { return false }
    let id = String(decoding: model.prefix(while: { $0 != 0 }), as: UTF8.self)
    return [
      "MacBookAir10,1", "Mac14,2", "Mac14,15", "Mac15,12", "Mac15,13", "Mac16,12", "Mac16,13",
    ].contains(id)
  }()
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
  static func sensors(_ metric: Metric, controller: SensorController?) -> [SensorValue] {
    guard !(metric == .fans && fanless), let controller else { return [] }
    if metric == .fans { return fanValues(read: controller.read) }
    #if arch(arm64)
      let groups = [
        (
          "CPU",
          [
            "Tp01", "Tp05", "Tp09", "Tp0D", "Tp0X", "Tp0b", "Tp0f", "Tp0j", "Tp1h", "Tp1t", "Tp1p",
            "Tp1l",
          ]
        ), ("GPU", ["Tg0f", "Tg0j", "Tg0P", "Tg0T"]), ("Battery", ["TB0T"]),
      ]
    #else
      let groups = [
        ("CPU", ["TC0P", "TC0D", "TC0E"]), ("GPU", ["TG0P", "TG0D"]), ("Battery", ["TB0T"]),
      ]
    #endif
    return groups.compactMap { name, keys in
      let probes = keys.compactMap { controller.read($0) }.filter { (1...130).contains($0) }
      guard let peak = probes.max() else { return nil }
      return SensorValue(name: name, value: peak)
    }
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
