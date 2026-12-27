import Darwin
import Foundation
import IOKit.ps
import QuotaBarCore

struct BatteryDetails {
    var cycles: Int?
    var maximum: Int?
    var remaining: TimeInterval?

    static func read() -> Self {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return Self() }
        defer { IOObjectRelease(service) }
        func property(_ key: String) -> Any? {
            IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
        }
        let data = property("BatteryData") as? [String: Any]
        let design = property("DesignCapacity") as? Double ?? data?["DesignCapacity"] as? Double
        let current = property("NominalChargeCapacity") as? Double ?? data?["NominalChargeCapacity"] as? Double
            ?? property("AppleRawMaxCapacity") as? Double ?? data?["FullChargeCapacity"] as? Double
        var result = Self(cycles: property("CycleCount") as? Int)
        if let design, let current, design > 0, current > 0 {
            result.maximum = min(100, Int((current / design * 100).rounded()))
        }
        let time = IOPSGetTimeRemainingEstimate()
        if time > 0 { result.remaining = time }
        return result
    }
}

enum SystemReadings {
    static func cpu() -> CPUTicks? {
        var ticks = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: ticks) / MemoryLayout<integer_t>.size)
        let status = withUnsafeMutablePointer(to: &ticks) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard status == KERN_SUCCESS else { return nil }
        let (user, system, idle, nice) = ticks.cpu_ticks
        return CPUTicks(busy: UInt64(user) + UInt64(system) + UInt64(nice), idle: UInt64(idle))
    }

    static func ram() -> Capacity? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: stats) / MemoryLayout<integer_t>.size)
        let status = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard status == KERN_SUCCESS else { return nil }
        // Exclude file-backed caches and purgeable pages.
        let pages = Int64(stats.internal_page_count) - Int64(stats.purgeable_count)
            + Int64(stats.wire_count) + Int64(stats.compressor_page_count)
        return Capacity(total: Int64(ProcessInfo.processInfo.physicalMemory), used: pages * Int64(vm_kernel_page_size))
    }

    static func disk() -> Capacity? {
        let values = try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: [
            .volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey
        ])
        guard let total = values?.volumeTotalCapacity,
              let free = values?.volumeAvailableCapacityForImportantUsage ?? values?.volumeAvailableCapacity.map(Int64.init)
        else { return nil }
        return Capacity(total: Int64(total), used: max(0, Int64(total) - free))
    }

    /// Use 64-bit counters on physical interfaces to avoid counting VPN traffic twice.
    static func network() -> NetworkSample? {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var size = 0
        guard sysctl(&mib, 6, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = Data(count: size)
        guard buffer.withUnsafeMutableBytes({ sysctl(&mib, 6, $0.baseAddress, &size, nil, 0) }) == 0 else { return nil }
        return buffer.withUnsafeBytes { raw in
            var sample = NetworkSample(time: ProcessInfo.processInfo.systemUptime)
            var offset = 0
            while offset + 4 <= size {
                let length = Int(raw.loadUnaligned(fromByteOffset: offset, as: UInt16.self))
                guard length >= 4, offset + length <= size else { break }
                defer { offset += length }
                guard raw[offset + 3] == RTM_IFINFO2, length >= MemoryLayout<if_msghdr2>.size else { continue }
                let message = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                var name = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
                guard if_indextoname(UInt32(message.ifm_index), &name) != nil else { continue }
                let key = String(cString: name)
                guard key.hasPrefix("en") else { continue }
                sample.interfaces[key] = (message.ifm_data.ifi_ibytes, message.ifm_data.ifi_obytes)
            }
            return sample
        }
    }
}
