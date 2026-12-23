import Darwin
import IOKit

enum SMCOpenResult {
    case opened(any SMCConnection)
    /// The IOKit service does not exist on this Mac.
    case notFound
    case failed(kern_return_t)
}

protocol SMCConnection: AnyObject {
    /// One `IOConnectCallStructMethod` call. `nil` if the kernel return is not `KERN_SUCCESS`. The caller checks `result`.
    func call(_ input: SMCParamStruct) -> SMCParamStruct?
    func close()
}

extension SMCConnection {
    func close() {}
}

protocol SMCTransport {
    func open(service: String) -> SMCOpenResult
}

struct LiveSMCTransport: SMCTransport {
    func open(service: String) -> SMCOpenResult {
        var iterator: io_iterator_t = 0
        let match = IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(service), &iterator)
        guard match == KERN_SUCCESS else { return .failed(match) }
        defer { IOObjectRelease(iterator) }

        let device = IOIteratorNext(iterator)
        guard device != 0 else { return .notFound }
        defer { IOObjectRelease(device) }

        var connection: io_connect_t = 0
        let result = IOServiceOpen(device, mach_task_self_, 0, &connection)
        guard result == KERN_SUCCESS else { return .failed(result) }
        return .opened(LiveSMCConnection(connection))
    }
}

final class LiveSMCConnection: SMCConnection {
    private var connection: io_connect_t

    init(_ connection: io_connect_t) {
        self.connection = connection
    }

    deinit {
        close()
    }

    func close() {
        guard connection != 0 else { return }
        IOServiceClose(connection)
        connection = 0
    }

    func call(_ input: SMCParamStruct) -> SMCParamStruct? {
        guard connection != 0 else { return nil }
        var input = input
        var output = SMCParamStruct()
        let size = MemoryLayout<SMCParamStruct>.stride
        var outputSize = size
        let result = IOConnectCallStructMethod(connection, 2, &input, size, &output, &outputSize)
        guard result == KERN_SUCCESS, outputSize == size else { return nil }
        return output
    }
}

struct SMCKeyInfoData {
    var dataSize: UInt32 = 0
    var dataType: UInt32 = 0
    var dataAttributes: UInt8 = 0
}

struct SMCVersion {
    var major: UInt8 = 0
    var minor: UInt8 = 0
    var build: UInt8 = 0
    var reserved: UInt8 = 0
    var release: UInt16 = 0
}

struct SMCPLimitData {
    var version: UInt16 = 0
    var length: UInt16 = 0
    var cpuPLimit: UInt32 = 0
    var gpuPLimit: UInt32 = 0
    var memPLimit: UInt32 = 0
}

/// Must match the 80-byte C layout: `keyInfo` at 28, `result` at 40, `data8` at 42, `bytes` at 48.
struct SMCParamStruct {
    var key: UInt32 = 0
    var vers = SMCVersion()
    var pLimitData = SMCPLimitData()
    var keyInfo = SMCKeyInfoData()
    var padding: UInt16 = 0
    var result: UInt8 = 0
    var status: UInt8 = 0
    var data8: UInt8 = 0
    var data32: UInt32 = 0
    var bytes = (
        UInt8(0), UInt8(0), UInt8(0), UInt8(0), UInt8(0), UInt8(0), UInt8(0), UInt8(0),
        UInt8(0), UInt8(0), UInt8(0), UInt8(0), UInt8(0), UInt8(0), UInt8(0), UInt8(0),
        UInt8(0), UInt8(0), UInt8(0), UInt8(0), UInt8(0), UInt8(0), UInt8(0), UInt8(0),
        UInt8(0), UInt8(0), UInt8(0), UInt8(0), UInt8(0), UInt8(0), UInt8(0), UInt8(0)
    )
}
