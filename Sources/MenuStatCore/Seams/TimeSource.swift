import Darwin
import Foundation

struct MachTimebase: Sendable, Equatable {
    let numer: UInt32
    let denom: UInt32

    static func current() -> MachTimebase {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return MachTimebase(numer: info.numer, denom: info.denom)
    }

    func nanoseconds(fromTicks ticks: UInt64) -> UInt64 {
        guard denom > 0 else { return 0 }
        return UInt64(clamping: UInt128(ticks) * UInt128(numer) / UInt128(denom))
    }
}

protocol TimeSource {
    var timebase: MachTimebase { get }
    /// Monotonic awake time. Same epoch as `mach_absolute_time`, so it is comparable with scaled `ri_proc_start_abstime`.
    func uptimeNanoseconds() -> UInt64
    func wallDate() -> Date
}

struct LiveTimeSource: TimeSource {
    let timebase = MachTimebase.current()

    func uptimeNanoseconds() -> UInt64 { clock_gettime_nsec_np(CLOCK_UPTIME_RAW) }
    func wallDate() -> Date { Date() }
}
