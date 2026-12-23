import Darwin
import Foundation

protocol SysctlReading {
    /// Reads 4-byte and 8-byte integers. `nil` on error or any other size.
    func integer(_ name: String) -> Int64?
    func string(_ name: String) -> String?
    /// `vm.swapusage`
    func swapUsage() -> SwapUsage?
    /// `kern.boottime`
    func bootDate() -> Date?
}

struct LiveSysctl: SysctlReading {
    func integer(_ name: String) -> Int64? {
        var value: Int64 = 0
        var size = MemoryLayout<Int64>.size
        guard sysctlbyname(name, &value, &size, nil, 0) == 0 else { return nil }
        switch size {
        case MemoryLayout<Int64>.size: return value
        // A 4-byte value fills the low half on little-endian Apple Silicon.
        case MemoryLayout<Int32>.size: return Int64(Int32(truncatingIfNeeded: value))
        default: return nil
        }
    }

    func string(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        let string = String(nulTerminated: buffer.prefix(size))
        return string.isEmpty ? nil : string
    }

    func swapUsage() -> SwapUsage? {
        read("vm.swapusage", as: xsw_usage.self).map { SwapUsage(used: $0.xsu_used, total: $0.xsu_total) }
    }

    func bootDate() -> Date? {
        read("kern.boottime", as: timeval.self).map {
            Date(timeIntervalSince1970: Double($0.tv_sec) + Double($0.tv_usec) / 1_000_000)
        }
    }

    /// Reads one C structure. `nil` on error or if the kernel returns another size.
    /// The buffer uses `stride`, which equals C `sizeof`. `size` is shorter for `timeval`.
    private func read<T>(_ name: String, as _: T.Type) -> T? {
        var size = MemoryLayout<T>.stride
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: MemoryLayout<T>.alignment)
        defer { buffer.deallocate() }
        guard sysctlbyname(name, buffer, &size, nil, 0) == 0, size == MemoryLayout<T>.stride else { return nil }
        return buffer.load(as: T.self)
    }
}

extension String {
    /// Decodes a C buffer up to the first NUL. Invalid UTF-8 becomes U+FFFD, because the kernel
    /// can truncate a process name in the middle of a character.
    init(nulTerminated bytes: some Sequence<UInt8>) {
        self.init(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
    }
}
