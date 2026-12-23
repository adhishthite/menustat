import Foundation
@testable import MenuStatCore

final class FakeSMCTransport: SMCTransport {
    var results: [String: [SMCOpenResult]] = [:]
    private(set) var services: [String] = []

    func open(service: String) -> SMCOpenResult {
        services.append(service)
        guard var queue = results[service], !queue.isEmpty else { return .notFound }
        let result = queue.removeFirst()
        results[service] = queue
        return result
    }
}

struct FakeSMCKey {
    let type: String
    let bytes: [UInt8]
    var size: UInt32?
    var infoResult: UInt8 = 0
    var readResult: UInt8 = 0

    static func float(_ value: Float) -> Self {
        let littleEndian = value.bitPattern.littleEndian
        return Self(type: "flt ", bytes: withUnsafeBytes(of: littleEndian) { Array($0) })
    }

    static func byte(_ value: UInt8) -> Self {
        Self(type: "ui8 ", bytes: [value])
    }
}

final class FakeSMCConnection: SMCConnection {
    var keys: [String: FakeSMCKey] = [:]
    var failing = false
    private(set) var closeCount = 0
    private(set) var infoKeys: [String] = []
    private(set) var byteKeys: [String] = []

    init(fanCount: UInt8 = 1) {
        keys["FNum"] = .byte(fanCount)
    }

    func close() {
        closeCount += 1
    }

    func call(_ input: SMCParamStruct) -> SMCParamStruct? {
        let bigEndian = input.key.bigEndian
        guard let name = withUnsafeBytes(of: bigEndian, { String(bytes: $0, encoding: .utf8) }) else { return nil }

        switch input.data8 {
        case 9: infoKeys.append(name)
        case 5: byteKeys.append(name)
        default: return nil
        }
        guard !failing, closeCount == 0 else { return nil }

        var output = SMCParamStruct()
        guard let key = keys[name] else {
            output.result = 132
            return output
        }

        if input.data8 == 9 {
            output.result = key.infoResult
            output.keyInfo.dataSize = key.size ?? UInt32(key.bytes.count)
            output.keyInfo.dataType = key.type.utf8.reduce(0) { ($0 << 8) | UInt32($1) }
        } else {
            output.result = key.readResult
            withUnsafeMutableBytes(of: &output.bytes) { destination in
                destination.copyBytes(from: key.bytes.prefix(destination.count))
            }
        }
        return output
    }
}

final class FakeGPURegistry: GPURegistryReading {
    var properties: [String: Any] = [:]
    var error: TelemetryError?
    private(set) var invalidations = 0

    func acceleratorProperties() throws(TelemetryError) -> [String: Any] {
        if let error { throw error }
        return properties
    }

    func invalidateAccelerator() {
        invalidations += 1
    }
}
