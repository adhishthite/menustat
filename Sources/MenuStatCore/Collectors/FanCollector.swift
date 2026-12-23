/// Fan speeds from SMC. Fan count, key info and speed bounds are read once per connection.
final class FanCollector {
    /// An open connection and what it has already reported. Closing it drops the cache with it.
    private struct Session {
        let service: String
        let connection: any SMCConnection
        var fanCount: Int?
        var keyInfo: [String: SMCKeyInfoData] = [:]
        var bounds: [Int: (min: Int?, max: Int?)] = [:]
    }

    private let services = ["AppleSMCKeysEndpoint", "AppleSMC"]
    private let transport: any SMCTransport
    private let time: any TimeSource
    private var cached: Session?
    private var previousService: String?
    private var failure: (sample: FanSample, retryAfter: UInt64?)?
    private var backoffSeconds: UInt64 = 2

    init(transport: any SMCTransport, time: any TimeSource) {
        self.transport = transport
        self.time = time
    }

    func sample() -> FanSample {
        if let failure, failure.retryAfter.map({ time.uptimeNanoseconds() < $0 }) ?? true {
            let diagnostics = failure.sample.diagnostics
            return FanSample(metric: failure.sample.metric, diagnostics: FanDiagnostics(
                source: diagnostics.source, attemptedKeys: [], reportedFanCount: diagnostics.reportedFanCount
            ))
        }

        var attemptedKeys: [String] = []
        var reportedCount: Int?
        var source = services.joined(separator: " / ")
        var reason = "SMC services are not exposed on this Mac."
        let wasConnected = cached != nil

        if var session = cached {
            source = session.service
            switch readFans(&session, attemptedKeys: &attemptedKeys, reportedCount: &reportedCount) {
            case let .available(snapshot):
                cached = session
                return success(snapshot, source: source, keys: attemptedKeys, count: reportedCount)
            case .noFans:
                closeCachedConnection()
                return failure("No fans reported by SMC.", source: source, keys: attemptedKeys, count: reportedCount, permanent: false)
            case let .failed(message):
                reason = message
                closeCachedConnection()
            }
        }

        var missingServices = 0
        let candidates = previousService.map { service in [service] + services.filter { $0 != service } } ?? services
        for service in candidates {
            switch transport.open(service: service) {
            case .notFound:
                missingServices += 1
            case let .failed(code):
                source = service
                reason = "Could not open \(service) (\(code))."
            case let .opened(connection):
                source = service
                var session = Session(service: service, connection: connection)
                switch readFans(&session, attemptedKeys: &attemptedKeys, reportedCount: &reportedCount) {
                case let .available(snapshot):
                    cached = session
                    previousService = service
                    return success(snapshot, source: source, keys: attemptedKeys, count: reportedCount)
                case .noFans:
                    connection.close()
                    return failure(
                        "No fans reported by SMC.", source: source, keys: attemptedKeys,
                        count: reportedCount, permanent: previousService == nil
                    )
                case let .failed(message):
                    connection.close()
                    reason = message
                }
                if wasConnected {
                    return failure(reason, source: source, keys: attemptedKeys, count: reportedCount, permanent: false)
                }
            }
        }

        return failure(
            reason, source: source, keys: attemptedKeys,
            count: reportedCount, permanent: previousService == nil && missingServices == services.count
        )
    }

    private func closeCachedConnection() {
        cached?.connection.close()
        cached = nil
    }

    private func success(_ snapshot: FanSnapshot, source: String, keys: [String], count: Int?) -> FanSample {
        failure = nil
        backoffSeconds = 2
        return FanSample(
            metric: Metric(.available(snapshot), updatedAt: time.wallDate()),
            diagnostics: FanDiagnostics(source: source, attemptedKeys: keys, reportedFanCount: count)
        )
    }

    private func failure(_ reason: String, source: String, keys: [String], count: Int?, permanent: Bool) -> FanSample {
        let sample = FanSample(
            metric: Metric(.unavailable(reason: reason), updatedAt: time.wallDate()),
            diagnostics: FanDiagnostics(source: source, attemptedKeys: keys, reportedFanCount: count)
        )
        let (deadline, overflow) = time.uptimeNanoseconds().addingReportingOverflow(backoffSeconds * 1_000_000_000)
        failure = (sample, permanent ? nil : (overflow ? .max : deadline))
        backoffSeconds = min(backoffSeconds * 2, 60)
        return sample
    }

    private enum ReadResult {
        case available(FanSnapshot)
        case noFans
        case failed(String)
    }

    private func readFans(_ session: inout Session, attemptedKeys: inout [String], reportedCount: inout Int?) -> ReadResult {
        var probe = Probe(session: session)
        defer {
            session = probe.session
            attemptedKeys += probe.keys
            if let count = session.fanCount { reportedCount = count }
        }

        do {
            if probe.session.fanCount == nil {
                guard case let .value(count?) = try probe.read("FNum"), let fanCount = Int(exactly: count), fanCount >= 0 else {
                    return .failed("SMC did not provide a valid fan count.")
                }
                probe.session.fanCount = fanCount
            }
            let fanCount = probe.session.fanCount ?? 0
            guard fanCount > 0 else { return .noFans }

            var fans: [FanReading] = []
            for index in 0..<min(fanCount, 16) {
                let prefix = "F" + String(index, radix: 16, uppercase: true)
                guard let rpm = try probe.read(prefix + "Ac").rpm else { continue }
                let bounds = try probe.bounds(index, prefix: prefix)
                fans.append(FanReading(index: index, rpm: rpm, minimumRPM: bounds.min, maximumRPM: bounds.max))
            }
            guard !fans.isEmpty else { return .failed("SMC reported fans but did not provide a valid speed.") }
            return .available(FanSnapshot(fans: fans))
        } catch {
            return .failed(error.reason)
        }
    }

    private enum Reading {
        /// SMC returned the key. `nil` if its type cannot be decoded.
        case value(Double?)
        /// SMC has no such key.
        case absent
        /// Any other SMC error. It can succeed next time.
        case failed

        var rpm: Int? {
            guard case let .value(value?) = self, value.isFinite, (0...100_000).contains(value) else { return nil }
            return Int(value.rounded())
        }

        var isDefinite: Bool {
            if case .failed = self { false } else { true }
        }

        init(errorResult: UInt8) {
            // 132 is "key not found".
            self = errorResult == 132 ? .absent : .failed
        }
    }

    private struct Probe {
        var session: Session
        var keys: [String] = []

        /// The speed limits do not change, so a definite answer for both is kept.
        mutating func bounds(_ index: Int, prefix: String) throws(TelemetryError) -> (min: Int?, max: Int?) {
            if let cached = session.bounds[index] { return cached }
            let minimum = try read(prefix + "Mn")
            let maximum = try read(prefix + "Mx")
            let bounds = (min: minimum.rpm, max: maximum.rpm)
            if minimum.isDefinite, maximum.isDefinite { session.bounds[index] = bounds }
            return bounds
        }

        mutating func read(_ key: String) throws(TelemetryError) -> Reading {
            var input = SMCParamStruct()
            input.key = fourCC(key)
            keys.append(key)

            let info: SMCKeyInfoData
            if let cached = session.keyInfo[key] {
                info = cached
            } else {
                input.data8 = 9 // Read key info.
                let output = try call(input, key: key)
                guard output.result == 0 else { return Reading(errorResult: output.result) }
                guard (1...32).contains(output.keyInfo.dataSize) else { return .failed }
                info = output.keyInfo
                session.keyInfo[key] = info
            }

            input.keyInfo = info
            input.data8 = 5 // Read bytes.
            let output = try call(input, key: key)
            guard output.result == 0 else {
                session.keyInfo[key] = nil
                return Reading(errorResult: output.result)
            }
            let bytes = withUnsafeBytes(of: output.bytes) { Array($0.prefix(Int(info.dataSize))) }
            return .value(decode(bytes, type: info.dataType))
        }

        private func call(_ input: SMCParamStruct, key: String) throws(TelemetryError) -> SMCParamStruct {
            guard let output = session.connection.call(input) else {
                throw TelemetryError(reason: "SMC connection failed while reading \(key).")
            }
            return output
        }

        private func decode(_ bytes: [UInt8], type: UInt32) -> Double? {
            switch (type, bytes.count) {
            case (fourCC("flt "), 4):
                let bits = bytes.reversed().reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
                return Double(Float(bitPattern: bits))
            case (fourCC("fpe2"), 2):
                return Double(bigEndian(bytes)) / 4
            case (fourCC("sp78"), 2):
                return Double(Int16(bitPattern: UInt16(bigEndian(bytes)))) / 256
            case (fourCC("ui8 "), 1), (fourCC("ui16"), 2), (fourCC("ui32"), 4):
                return Double(bigEndian(bytes))
            default:
                return nil
            }
        }

        private func bigEndian(_ bytes: [UInt8]) -> UInt32 {
            bytes.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        }

        private func fourCC(_ text: String) -> UInt32 {
            text.utf8.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        }
    }
}
