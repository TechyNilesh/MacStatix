// Reads CPU, memory, disk, GPU, temperature, battery and per-app usage from the system.

import AppKit
import IOKit
import IOKit.ps

// MARK: - Samples

struct CPUSample {
    let total: Double   // 0...1
    let user: Double
    let system: Double
}

struct MemorySample {
    let used: UInt64
    let total: UInt64
    let app: UInt64
    let wired: UInt64
    let compressed: UInt64
    let swapUsed: UInt64
    let swapTotal: UInt64
    let pressure: Int32   // 1 normal, 2 warning, 4 critical
    var fraction: Double { total > 0 ? Double(used) / Double(total) : 0 }
}

struct DiskSample {
    let free: Int64
    let total: Int64
    var used: Int64 { max(total - free, 0) }
    var fraction: Double { total > 0 ? Double(used) / Double(total) : 0 }
}

struct BatterySample {
    let percent: Int
    let charging: Bool
    let pluggedIn: Bool
}

struct AppUsage: Identifiable {
    let id: String
    let name: String
    let bundlePath: String?
    var memory: UInt64
    var cpu: Double?      // percent of one core, nil until two readings exist
    var processes: Int
}

struct MachineInfo {
    let model: String
    let chip: String
    let osVersion: String
    let memory: UInt64
    let cores: Int
    let performanceCores: Int
    let efficiencyCores: Int

    static let current = MachineInfo()

    private init() {
        var model = MachineInfo.string("hw.model") ?? "Mac"
        let entry = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/product")
        if entry != 0 {
            if let data = IORegistryEntryCreateCFProperty(entry, "product-name" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? Data {
                let name = String(decoding: data, as: UTF8.self).trimmingCharacters(in: CharacterSet(charactersIn: "\0"))
                if !name.isEmpty { model = name }
            }
            IOObjectRelease(entry)
        }
        self.model = model
        chip = MachineInfo.string("machdep.cpu.brand_string") ?? "Unknown chip"
        let version = ProcessInfo.processInfo.operatingSystemVersion
        osVersion = "macOS \(version.majorVersion).\(version.minorVersion)"
            + (version.patchVersion > 0 ? ".\(version.patchVersion)" : "")
        memory = ProcessInfo.processInfo.physicalMemory
        cores = ProcessInfo.processInfo.processorCount
        performanceCores = MachineInfo.int("hw.perflevel0.logicalcpu") ?? 0
        efficiencyCores = MachineInfo.int("hw.perflevel1.logicalcpu") ?? 0
    }

    static func string(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        return String(cString: buffer)
    }

    static func int(_ name: String) -> Int? {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname(name, &value, &size, nil, 0) == 0 else { return nil }
        return Int(value)
    }
}

// MARK: - Sampler

final class Sampler {
    private let host = mach_host_self()
    private var previousTicks: (UInt32, UInt32, UInt32, UInt32)?
    private var previousCoreTicks: [[UInt32]] = []

    private struct ProcessIdentity {
        let key: String
        let name: String
        let bundlePath: String?
    }
    private var identities: [pid_t: ProcessIdentity] = [:]
    private var previousCPUTime: [pid_t: UInt64] = [:]
    private var previousProcessTime: UInt64 = 0

    /// CPU load since the previous call. The first call returns nil.
    func cpu() -> CPUSample? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(
            MemoryLayout<host_cpu_load_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }

        let now = info.cpu_ticks   // (user, system, idle, nice)
        defer { previousTicks = now }
        guard let before = previousTicks else { return nil }

        // Tick counters are 32-bit and wrap, so subtract with wrapping.
        let user = Double(now.0 &- before.0) + Double(now.3 &- before.3)
        let system = Double(now.1 &- before.1)
        let idle = Double(now.2 &- before.2)
        let all = user + system + idle
        guard all > 0 else { return nil }
        return CPUSample(total: (user + system) / all, user: user / all, system: system / all)
    }

    /// Load of each core (0...1) since the previous call. Empty on the first call.
    func cores() -> [Double] {
        var processorCount: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(host, PROCESSOR_CPU_LOAD_INFO, &processorCount, &info, &infoCount) == KERN_SUCCESS,
              let info
        else { return [] }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info),
                          vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride))
        }

        let states = Int(CPU_STATE_MAX)
        var now: [[UInt32]] = []
        for core in 0..<Int(processorCount) {
            now.append((0..<states).map { UInt32(bitPattern: info[core * states + $0]) })
        }
        defer { previousCoreTicks = now }
        guard previousCoreTicks.count == now.count else { return [] }

        return zip(now, previousCoreTicks).map { current, before in
            let user = Double(current[Int(CPU_STATE_USER)] &- before[Int(CPU_STATE_USER)])
                + Double(current[Int(CPU_STATE_NICE)] &- before[Int(CPU_STATE_NICE)])
            let system = Double(current[Int(CPU_STATE_SYSTEM)] &- before[Int(CPU_STATE_SYSTEM)])
            let idle = Double(current[Int(CPU_STATE_IDLE)] &- before[Int(CPU_STATE_IDLE)])
            let all = user + system + idle
            return all > 0 ? (user + system) / all : 0
        }
    }

    /// Forgets earlier per-core and per-app readings, so the next ones cover a fresh interval.
    func resetDetailReadings() {
        previousCoreTicks = []
        previousCPUTime = [:]
        previousProcessTime = 0
        identities = [:]
    }

    /// Memory used, counted the way Activity Monitor does: app memory + wired + compressed.
    func memory() -> MemorySample? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }

        var pageSize: vm_size_t = 0
        host_page_size(host, &pageSize)
        let page = UInt64(pageSize)

        let internalPages = UInt64(stats.internal_page_count)
        let purgeable = UInt64(stats.purgeable_count)
        let app = (internalPages > purgeable ? internalPages - purgeable : 0) * page
        let wired = UInt64(stats.wire_count) * page
        let compressed = UInt64(stats.compressor_page_count) * page

        var swap = xsw_usage()
        var swapSize = MemoryLayout<xsw_usage>.size
        sysctlbyname("vm.swapusage", &swap, &swapSize, nil, 0)

        var pressure: Int32 = 1
        var pressureSize = MemoryLayout<Int32>.size
        sysctlbyname("kern.memorystatus_vm_pressure_level", &pressure, &pressureSize, nil, 0)

        return MemorySample(
            used: app + wired + compressed,
            total: ProcessInfo.processInfo.physicalMemory,
            app: app, wired: wired, compressed: compressed,
            swapUsed: swap.xsu_used, swapTotal: swap.xsu_total,
            pressure: pressure)
    }

    /// Free space on the startup disk, as Finder reports it.
    func disk() -> DiskSample? {
        let url = URL(fileURLWithPath: NSHomeDirectory())
        guard let values = try? url.resourceValues(forKeys: [
            .volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey,
        ]),
            let total = values.volumeTotalCapacity,
            let free = values.volumeAvailableCapacityForImportantUsage
        else { return nil }
        return DiskSample(free: free, total: Int64(total))
    }

    /// GPU load (0...1), from the graphics driver's own statistics.
    func gpu() -> Double? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator)
            == KERN_SUCCESS
        else { return nil }
        defer { IOObjectRelease(iterator) }

        var busiest: Double?
        while true {
            let service = IOIteratorNext(iterator)
            guard service != 0 else { break }
            defer { IOObjectRelease(service) }
            guard let stats = IORegistryEntryCreateCFProperty(
                service, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? [String: Any],
                let value = stats["Device Utilization %"] as? NSNumber
            else { continue }
            busiest = max(busiest ?? 0, min(value.doubleValue / 100, 1))
        }
        return busiest
    }

    /// Hottest CPU die sensor in °C, or nil when the Mac exposes none.
    func temperature() -> Double? {
        let value = ms_cpu_temperature()
        return value > 0 ? value : nil
    }

    func battery() -> BatterySample? {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [AnyObject]
        else { return nil }
        for source in sources {
            guard let info = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any],
                  info[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let current = info[kIOPSCurrentCapacityKey] as? Int,
                  let maximum = info[kIOPSMaxCapacityKey] as? Int, maximum > 0
            else { continue }
            return BatterySample(
                percent: current * 100 / maximum,
                charging: info[kIOPSIsChargingKey] as? Bool ?? false,
                pluggedIn: info[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue)
        }
        return nil
    }

    /// Time since the Mac started, including sleep.
    func uptime() -> TimeInterval {
        var boot = timeval()
        var size = MemoryLayout<timeval>.size
        guard sysctlbyname("kern.boottime", &boot, &size, nil, 0) == 0, boot.tv_sec > 0 else {
            return ProcessInfo.processInfo.systemUptime
        }
        return Date().timeIntervalSince1970 - Double(boot.tv_sec)
    }

    // MARK: Per-app usage

    /// The apps using the most memory. Helper processes are counted with their app.
    /// Only this user's processes can be read without admin rights.
    func topApps(limit: Int) -> [AppUsage] {
        let estimate = proc_listallpids(nil, 0)
        guard estimate > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(estimate) + 64)
        let count = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.stride)))
        guard count > 0 else { return [] }

        // Process CPU times and mach_absolute_time share a unit, so their ratio needs no conversion.
        let now = mach_absolute_time()
        let elapsed = previousProcessTime > 0 ? now - previousProcessTime : 0
        var cpuTimes: [pid_t: UInt64] = [:]
        var groups: [String: AppUsage] = [:]

        for pid in pids.prefix(count) where pid > 0 {
            var usage = rusage_info_v2()
            let failed = withUnsafeMutablePointer(to: &usage) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                    proc_pid_rusage(pid, RUSAGE_INFO_V2, $0)
                }
            }
            guard failed == 0 else { continue }

            let cpuTime = usage.ri_user_time + usage.ri_system_time
            cpuTimes[pid] = cpuTime
            var cpu: Double?
            if elapsed > 0, let before = previousCPUTime[pid], cpuTime >= before {
                cpu = Double(cpuTime - before) / Double(elapsed) * 100
            }

            let identity = identities[pid] ?? resolveIdentity(pid)
            identities[pid] = identity
            var group = groups[identity.key] ?? AppUsage(
                id: identity.key, name: identity.name, bundlePath: identity.bundlePath,
                memory: 0, cpu: nil, processes: 0)
            group.memory += usage.ri_phys_footprint
            if let cpu { group.cpu = (group.cpu ?? 0) + cpu }
            group.processes += 1
            groups[identity.key] = group
        }

        previousCPUTime = cpuTimes
        previousProcessTime = now
        identities = identities.filter { cpuTimes[$0.key] != nil }
        return Array(groups.values.sorted { $0.memory > $1.memory }.prefix(limit))
    }

    private func path(of pid: pid_t) -> String {
        var buffer = [CChar](repeating: 0, count: 4096)
        return proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 ? String(cString: buffer) : ""
    }

    /// The outermost .app bundle a path lies in.
    private func bundle(in path: String) -> String? {
        guard let range = path.range(of: ".app/") else { return nil }
        return String(path[..<range.lowerBound]) + ".app"
    }

    private func resolveIdentity(_ pid: pid_t) -> ProcessIdentity {
        let path = path(of: pid)
        var bundlePath = bundle(in: path)

        // System helper processes (such as web content) count with the app they work for.
        if bundlePath == nil, path.hasPrefix("/System/") || path.hasPrefix("/usr/libexec/") {
            let responsible = ms_responsible_pid(pid)
            if responsible > 1, responsible != pid {
                bundlePath = bundle(in: self.path(of: responsible))
            }
        }
        if let bundlePath {
            let name = ((bundlePath as NSString).lastPathComponent as NSString).deletingPathExtension
            return ProcessIdentity(key: bundlePath, name: name, bundlePath: bundlePath)
        }

        // A command-line program: use its file name, skipping version-number folders
        // (for example .../claude/versions/2.1.353 becomes "claude").
        var components = path.split(separator: "/").map(String.init)
        while components.count > 1, let last = components.last,
              last.first?.isNumber == true || ["versions", "bin", "current"].contains(last.lowercased()) {
            components.removeLast()
        }
        let name = components.last ?? "pid \(pid)"
        return ProcessIdentity(key: "process:" + name, name: name, bundlePath: nil)
    }
}

// MARK: - Formatting

func percent(_ fraction: Double) -> String {
    "\(Int((fraction * 100).rounded()))%"
}

private func byteFormatter(_ style: ByteCountFormatter.CountStyle) -> ByteCountFormatter {
    let formatter = ByteCountFormatter()
    formatter.countStyle = style
    formatter.allowsNonnumericFormatting = false   // "0 KB", not "Zero KB"
    return formatter
}
private let memoryFormatter = byteFormatter(.memory)
private let diskFormatter = byteFormatter(.file)

func memoryString(_ bytes: UInt64) -> String {
    memoryFormatter.string(fromByteCount: Int64(bytes))
}

func diskString(_ bytes: Int64) -> String {
    diskFormatter.string(fromByteCount: bytes)
}

func pressureName(_ level: Int32) -> String {
    switch level {
    case 2: return "Warning"
    case 4: return "Critical"
    default: return "Normal"
    }
}

func uptimeString(_ seconds: TimeInterval) -> String {
    let minutes = Int(seconds) / 60
    let days = minutes / 1440, hours = (minutes % 1440) / 60, mins = minutes % 60
    if days > 0 { return "\(days)d \(hours)h" }
    if hours > 0 { return "\(hours)h \(mins)m" }
    return "\(mins)m"
}
