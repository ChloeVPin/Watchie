import Foundation
import IOKit.ps

protocol Sampling: Sendable {
  func sample(_ metrics: [Metric], detail: Metric?) async -> Sample
  func reset() async
}
actor Collector: Sampling {
  private var controller: SensorController?
  private var diskMeter = DiskMeter()
  private var cpu: Pair?
  private var traffic: [String: Pair]?
  private var previousTime: Double?
  private var times: [Int32: UInt64] = [:]
  private var taskTime: Double?
  private var processDenied = false
  func reset() {
    controller = nil
    diskMeter = DiskMeter()
    cpu = nil
    traffic = nil
    previousTime = nil
    times = [:]
    taskTime = nil
  }
  func sample(_ metrics: [Metric], detail: Metric?) -> Sample {
    var result = Sample(detail: detail)
    let now = ProcessInfo.processInfo.systemUptime
    let elapsed = now - (previousTime ?? now)
    if Task.isCancelled { return result }
    if metrics.contains(.network) { previousTime = now }
    for metric in metrics {
      switch metric {
      case .io: result.readings[metric] = diskMeter.measure(Hardware.drives(), at: now)
      case .temperature, .fans:
        if controller == nil && (metric == .temperature || !Hardware.fanless) {
          controller = SensorController()
        }
        let sensors = Hardware.sensors(metric, controller: controller)
        if controller?.disconnected == true { controller = nil }
        if let peak = sensors.max(by: { $0.value < $1.value }) {
          result.readings[metric] = Reading(
            peak.value, peak.name + " · highest", breakdown: sensors)
        } else {
          result.readings[metric] = Reading(
            nil,
            metric == .fans
              ? (Hardware.fanless ? "Fanless Mac" : "Fan sensors unavailable")
              : "No readable probes")
        }
      case .cpu:
        let current = cpuTicks()
        let load = current?.usage(from: cpu)
        cpu = current
        if let load {
          result.readings[metric] = Reading(
            load, "\(ProcessInfo.processInfo.activeProcessorCount) logical cores")
        } else {
          result.readings[metric] = current == nil ? Reading(nil, "Counter unavailable") : .pending
        }
      case .memory: result.readings[metric] = memory()
      case .disk:
        do {
          let resource = try URL(filePath: "/System/Volumes/Data").resourceValues(forKeys: [
            .volumeTotalCapacityKey, .volumeAvailableCapacityKey,
          ])
          result.readings[metric] = Reading(nil, "Volume unavailable")
          if let total = resource.volumeTotalCapacity,
            let available = resource.volumeAvailableCapacity, total > 0, available >= 0,
            available <= total
          {
            result.readings[metric] = Reading(
              100 * Double(total - available) / Double(total),
              "\(bytes(Double(available))) free of \(bytes(Double(total)))")
          }
        } catch {
          result.readings[metric] = Reading(
            nil,
            (error as NSError).code == NSFileReadNoPermissionError
              ? "Permission denied" : "Volume unavailable")
        }
      case .battery: result.readings[metric] = battery()
      case .thermal:
        let state = ProcessInfo.processInfo.thermalState
        result.readings[metric] = Reading(Double(state.rawValue), "System pressure")
      case .gpu: result.readings[metric] = graphics()
      case .network:
        let current = network()
        if let (down, up) = current?.transfer(from: traffic), elapsed > 0 {
          result.readings[metric] = Reading(
            (down + up) / elapsed, "↓ \(bytes(down/elapsed))/s    ↑ \(bytes(up/elapsed))/s")
        } else {
          result.readings[metric] = current == nil ? Reading(nil, "No active interface") : .pending
        }
        traffic = current
      }
    }
    if detail == .cpu || detail == .memory {
      let warming = detail == .cpu && times.isEmpty
      result.processes = processes(cpu: detail == .cpu, now: now)
      if result.processes.isEmpty && (!warming || times.isEmpty) {
        result.processState =
          processDenied ? "Permission denied for process readings" : "No readable processes"
      }
    } else {
      times = [:]
      taskTime = nil
    }
    return result
  }
  private func processes(cpu: Bool, now: Double) -> [ProcessRow] {
    var ids = [Int32](repeating: 0, count: max(128, Int(proc_listallpids(nil, 0)) + 64))
    let count = ids.withUnsafeMutableBytes { proc_listallpids($0.baseAddress, Int32($0.count)) }
    processDenied = false
    guard count > 0 else {
      processDenied = errno == EPERM || errno == EACCES
      return []
    }
    var next = [Int32: UInt64]()
    var rows: [(Int32, Double)] = []
    var base = mach_timebase_info_data_t()
    mach_timebase_info(&base)
    for id in ids.prefix(Int(count)) where id > 0 {
      var info = proc_taskinfo()
      let size = Int32(MemoryLayout.size(ofValue: info))
      guard proc_pidinfo(id, PROC_PIDTASKINFO, 0, &info, size) == size else {
        if errno == EPERM || errno == EACCES { processDenied = true }
        continue
      }
      if cpu {
        let total = info.pti_total_user + info.pti_total_system
        next[id] = total
        guard let last = times[id], total >= last, let taskTime, now > taskTime else { continue }
        let nanos = Double(total - last) * Double(base.numer) / Double(base.denom)
        rows.append((id, nanos / (now - taskTime) / 1e7))
      } else {
        rows.append((id, Double(info.pti_resident_size)))
      }
    }
    times = next
    taskTime = now
    return rows.sorted { $0.1 > $1.1 }.prefix(5).map { pid, value in
      var name = [CChar](repeating: 0, count: 256)
      let n = proc_name(pid, &name, 256)
      return ProcessRow(
        pid: pid,
        name: n > 0
          ? String(decoding: name.prefix(Int(n)).map { UInt8(bitPattern: $0) }, as: UTF8.self)
          : "PID \(pid)", value: value)
    }
  }
}
private let hostPort = mach_host_self()
private func cpuTicks() -> Pair? {
  var info = host_cpu_load_info()
  var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / 4)
  let status = withUnsafeMutablePointer(to: &info) { ptr in
    ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
      host_statistics(hostPort, HOST_CPU_LOAD_INFO, $0, &count)
    }
  }
  guard status == KERN_SUCCESS else { return nil }
  let (user, system, idle, nice) = info.cpu_ticks
  return Pair(a: UInt64(user) + UInt64(system) + UInt64(nice), b: UInt64(idle))
}
private func memory() -> Reading {
  var data = vm_statistics64()
  var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: data) / 4)
  let status = withUnsafeMutablePointer(to: &data) { ptr in
    ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
      host_statistics64(hostPort, HOST_VM_INFO64, $0, &count)
    }
  }
  guard status == KERN_SUCCESS else { return Reading() }
  let used =
    (Double(data.active_count) + Double(data.wire_count) + Double(data.compressor_page_count))
    * Double(getpagesize())
  let total = Double(ProcessInfo.processInfo.physicalMemory)
  return Reading(100 * used / total, "\(bytes(used)) of \(bytes(total))")
}
private func network() -> [String: Pair]? {
  // NET_RT_IFLIST2 provides 64-bit byte counters even on fast links.
  var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
  var size = 0
  guard sysctl(&mib, 6, nil, &size, nil, 0) == 0, size > 0 else { return nil }
  var data = Data(count: size)
  let result = data.withUnsafeMutableBytes { sysctl(&mib, 6, $0.baseAddress, &size, nil, 0) }
  guard result == 0, size <= data.count else { return nil }
  return data.withUnsafeBytes { bytes in
    var counters: [String: Pair] = [:]
    var offset = 0
    let header = MemoryLayout<if_msghdr2>.size
    let nameOffset = MemoryLayout<sockaddr_dl>.offset(of: \.sdl_data)!
    let lengthOffset = MemoryLayout<sockaddr_dl>.offset(of: \.sdl_nlen)!
    while offset + 4 <= size {
      let length = Int(bytes.loadUnaligned(fromByteOffset: offset, as: UInt16.self))
      guard length >= 4, length <= size - offset else { return nil }
      defer { offset += length }
      guard bytes[offset + 3] == RTM_IFINFO2, length >= MemoryLayout<if_msghdr2>.size else {
        continue
      }
      let message = bytes.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
      guard message.ifm_flags & IFF_RUNNING != 0 else { continue }
      // NET_RT_IFLIST2 already includes the link name. if_indextoname re-reads the interface list.
      let address = offset + header
      let key: String
      if message.ifm_addrs & (RTA_IFP | (RTA_IFP - 1)) == RTA_IFP,
        length >= header + nameOffset, bytes[address + 1] == AF_LINK,
        Int(bytes[address]) <= length - header, Int(bytes[address + lengthOffset]) > 0,
        nameOffset + Int(bytes[address + lengthOffset]) <= Int(bytes[address])
      {
        let begin = address + nameOffset
        key = String(
          decoding: bytes[begin..<(begin + Int(bytes[address + lengthOffset]))], as: UTF8.self)
      } else {
        var name = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
        guard let interface = if_indextoname(UInt32(message.ifm_index), &name) else { continue }
        key = String(cString: interface)
      }
      guard key.hasPrefix("en") else { continue }
      counters[key] = Pair(a: message.ifm_data.ifi_ibytes, b: message.ifm_data.ifi_obytes)
    }
    return counters.isEmpty ? nil : counters
  }
}
private func battery() -> Reading {
  guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
    let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef]
  else { return Reading() }
  for source in sources {
    guard
      let dict = IOPSGetPowerSourceDescription(snapshot, source)?.takeUnretainedValue()
        as? [String: Any], dict["Type"] as? String == "InternalBattery",
      let charge = dict["Current Capacity"] as? Int, let capacity = dict["Max Capacity"] as? Int,
      capacity > 0, charge <= capacity
    else { continue }
    return Reading(
      100 * Double(charge) / Double(capacity),
      dict["Is Charging"] as? Bool == true
        ? "Charging" : dict["Power Source State"] as? String ?? "Internal battery")
  }
  return Reading(nil, "No internal battery detected")
}
private func graphics() -> Reading {
  var list: io_iterator_t = 0
  guard
    IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &list)
      == KERN_SUCCESS
  else { return Reading() }
  defer { IOObjectRelease(list) }
  while true {
    let entry = IOIteratorNext(list)
    guard entry != 0 else { break }
    defer { IOObjectRelease(entry) }
    if let stats = IORegistryEntryCreateCFProperty(
      entry, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
      as? [String: Any], let value = stats["Device Utilization %"] as? NSNumber,
      (0...100).contains(value.doubleValue)
    {
      return Reading(value.doubleValue, "Device utilization")
    }
  }
  return Reading(nil, "Driver counter unavailable")
}
