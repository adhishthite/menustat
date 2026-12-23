import Darwin

struct CoreTicks: Sendable, Equatable {
    var user: UInt32
    var system: UInt32
    var idle: UInt32
    var nice: UInt32
}

/// Page counts, copied from `vm_statistics64` without changes.
struct VMCounters: Sendable, Equatable {
    var free: UInt64 = 0
    var speculative: UInt64 = 0
    var active: UInt64 = 0
    var inactive: UInt64 = 0
    var wired: UInt64 = 0
    var compressor: UInt64 = 0
    var purgeable: UInt64 = 0
    var `internal`: UInt64 = 0
    var external: UInt64 = 0
}

protocol HostStatisticsProviding {
    func coreTicks() throws(TelemetryError) -> [CoreTicks]
    func vmCounters() throws(TelemetryError) -> VMCounters
    func pageSize() throws(TelemetryError) -> UInt64
}

/// Holds one host port send right for its lifetime. Each port request adds a reference that the owner must release.
final class LiveHostStatistics: HostStatisticsProviding {
    private let hostPort: mach_port_t

    init() {
        hostPort = mach_host_self()
    }

    deinit {
        mach_port_deallocate(mach_task_self_, hostPort)
    }

    /// Uses `host_processor_info` only. `host_statistics` returns cached counters for short intervals.
    func coreTicks() throws(TelemetryError) -> [CoreTicks] {
        var processorCount = natural_t(0)
        var processorInfo: processor_info_array_t?
        var infoCount = mach_msg_type_number_t(0)
        let result = host_processor_info(hostPort, PROCESSOR_CPU_LOAD_INFO, &processorCount, &processorInfo, &infoCount)
        guard result == KERN_SUCCESS, let processorInfo else {
            throw TelemetryError(reason: "host_processor_info failed (\(result))")
        }
        defer {
            let byteCount = vm_size_t(infoCount) * vm_size_t(MemoryLayout<integer_t>.stride)
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: processorInfo), byteCount)
        }
        return Self.decodeCoreTicks(UnsafeBufferPointer(start: processorInfo, count: Int(infoCount)))
    }

    /// The counters are unsigned. The C array type is signed, so a plain conversion traps above `Int32.max`.
    static func decodeCoreTicks(_ info: UnsafeBufferPointer<integer_t>) -> [CoreTicks] {
        let stateCount = Int(CPU_STATE_MAX)
        return stride(from: 0, to: info.count - stateCount + 1, by: stateCount).map { base in
            func ticks(_ state: Int32) -> UInt32 { UInt32(bitPattern: info[base + Int(state)]) }
            return CoreTicks(
                user: ticks(CPU_STATE_USER),
                system: ticks(CPU_STATE_SYSTEM),
                idle: ticks(CPU_STATE_IDLE),
                nice: ticks(CPU_STATE_NICE)
            )
        }
    }

    func vmCounters() throws(TelemetryError) -> VMCounters {
        var statistics = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &statistics) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(hostPort, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else {
            throw TelemetryError(reason: "host_statistics64 failed (\(result))")
        }
        return VMCounters(
            free: UInt64(statistics.free_count),
            speculative: UInt64(statistics.speculative_count),
            active: UInt64(statistics.active_count),
            inactive: UInt64(statistics.inactive_count),
            wired: UInt64(statistics.wire_count),
            compressor: UInt64(statistics.compressor_page_count),
            purgeable: UInt64(statistics.purgeable_count),
            internal: UInt64(statistics.internal_page_count),
            external: UInt64(statistics.external_page_count)
        )
    }

    func pageSize() throws(TelemetryError) -> UInt64 {
        var size = vm_size_t(0)
        let result = host_page_size(hostPort, &size)
        guard result == KERN_SUCCESS, size > 0 else {
            throw TelemetryError(reason: "host_page_size failed (\(result))")
        }
        return UInt64(size)
    }
}
