import Darwin
import Foundation

/// From one `proc_pid_rusage(RUSAGE_INFO_V4)` call.
struct ProcessCounters: Sendable, Equatable {
    /// `ri_proc_start_abstime`, Mach ticks. Changes on PID reuse, not on `exec`.
    let startTicks: UInt64
    /// `ri_uuid`, the Mach-O UUID. Changes on `exec`.
    let executableUUID: UUID
    /// `ri_user_time + ri_system_time`, Mach ticks.
    let cpuTicks: UInt64
    /// `ri_phys_footprint`
    let footprintBytes: UInt64
}

enum ProcessReadResult: Sendable, Equatable {
    case counters(ProcessCounters)
    /// Any error that does not mean the process is gone. In practice `EPERM`.
    case denied
    /// `ESRCH` or `ENOENT`: the process exited after the PID list was read. Not counted as inaccessible.
    case exited
}

protocol ProcessInspecting {
    /// Every live PID, including 0 (`kernel_task`).
    func processIDs() throws(TelemetryError) -> [pid_t]
    func read(_ pid: pid_t) -> ProcessReadResult
    func executablePath(_ pid: pid_t) -> String?
    func processName(_ pid: pid_t) -> String?
}

struct LiveProcessInspector: ProcessInspecting {
    func processIDs() throws(TelemetryError) -> [pid_t] {
        try Self.processIDs { proc_listallpids($0, $1) }
    }

    /// `list` has the contract of `proc_listallpids`: the buffer size is in bytes, the result is a PID count.
    static func processIDs(using list: (UnsafeMutableRawPointer?, Int32) -> Int32) throws(TelemetryError) -> [pid_t] {
        let estimate = Int(list(nil, 0))
        guard estimate > 0 else { throw TelemetryError(reason: "proc_listallpids failed (errno \(errno))") }

        // Headroom for processes that start between the two calls.
        var capacity = estimate + max(64, estimate / 4)
        var retried = false
        while true {
            var pids = [pid_t](repeating: 0, count: capacity)
            let count = Int(pids.withUnsafeMutableBytes { list($0.baseAddress, Int32($0.count)) })
            guard count > 0 else { throw TelemetryError(reason: "proc_listallpids failed (errno \(errno))") }
            // A full buffer can be a truncated list.
            if count >= capacity, !retried {
                capacity *= 2
                retried = true
                continue
            }
            // Cut to `count` first: the unused slots are zero, which is also the PID of `kernel_task`.
            return pids.prefix(count).filter { $0 >= 0 }
        }
    }

    func read(_ pid: pid_t) -> ProcessReadResult {
        var usage = rusage_info_v4()
        let errorCode = withUnsafeMutableBytes(of: &usage) { buffer in
            // The C signature says `rusage_info_t *`, but the kernel fills the whole struct at that address.
            let pointer = buffer.baseAddress?.assumingMemoryBound(to: rusage_info_t?.self)
            return proc_pid_rusage(pid, RUSAGE_INFO_V4, pointer) == 0 ? 0 : errno
        }
        guard errorCode == 0 else { return Self.failure(errorCode: errorCode) }
        return .counters(
            ProcessCounters(
                startTicks: usage.ri_proc_start_abstime,
                executableUUID: UUID(uuid: usage.ri_uuid),
                cpuTicks: usage.ri_user_time &+ usage.ri_system_time,
                footprintBytes: usage.ri_phys_footprint
            )
        )
    }

    static func failure(errorCode: Int32) -> ProcessReadResult {
        errorCode == ESRCH || errorCode == ENOENT ? .exited : .denied
    }

    func executablePath(_ pid: pid_t) -> String? {
        // `PROC_PIDPATHINFO_MAXSIZE`, which Swift does not import.
        var buffer = [UInt8](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return nil }
        return String(nulTerminated: buffer.prefix(Int(length)))
    }

    func processName(_ pid: pid_t) -> String? {
        var buffer = [UInt8](repeating: 0, count: 4 * Int(MAXCOMLEN))
        guard proc_name(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        let name = String(nulTerminated: buffer)
        return name.isEmpty ? nil : name
    }
}
