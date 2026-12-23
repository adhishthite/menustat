import XCTest
@testable import MenuStatCore

private struct NoGPU: GPURegistryReading {
    func acceleratorProperties() throws(TelemetryError) -> [String: Any] {
        throw TelemetryError(reason: "no accelerator")
    }
}

private struct OneFanSMC: SMCTransport {
    func open(service: String) -> SMCOpenResult {
        let connection = FakeSMCConnection()
        connection.keys["F0Ac"] = .float(2500)
        return .opened(connection)
    }
}

/// Sendable, so the test can inspect it after the sampler moves into the actor.
private final class SteppingHost: HostStatisticsProviding, @unchecked Sendable {
    private let lock = NSLock()
    private var reads: UInt32 = 0
    private var active = 0
    private var peak = 0

    var readCount: Int { lock.withLock { Int(reads) } }
    var peakConcurrency: Int { lock.withLock { peak } }

    /// Each read is 25 busy and 75 idle ticks after the one before.
    func coreTicks() throws(TelemetryError) -> [CoreTicks] {
        let step = lock.withLock {
            reads += 1
            active += 1
            peak = max(peak, active)
            return reads
        }
        usleep(1000)
        lock.withLock { active -= 1 }
        return [CoreTicks(user: step * 25, system: 0, idle: step * 75, nice: 0)]
    }

    func vmCounters() throws(TelemetryError) -> VMCounters { VMCounters() }
    func pageSize() throws(TelemetryError) -> UInt64 { 16384 }
}

final class TelemetryActorTests: XCTestCase {
    private func makeActor(host: SteppingHost) -> TelemetryActor {
        TelemetryActor(sampler: SystemSampler(
            time: FakeTimeSource(), host: host, sysctl: FakeSysctl(), clusters: FakeClusters(), processes: FakeProcesses(),
            gpu: NoGPU(), smc: OneFanSMC(), totalMemory: 16 << 30
        ))
    }

    func testPrimeThenSelectiveSample() async throws {
        let host = SteppingHost()
        let actor = makeActor(host: host)

        await actor.prime()
        let snapshot = await actor.sample(.cpu)

        XCTAssertEqual(try XCTUnwrap(snapshot.cpu.value).total, 0.25, accuracy: 1e-9)
        XCTAssertEqual(snapshot.memory, .notSampled)
        XCTAssertEqual(snapshot.gpu, .notSampled)
        XCTAssertEqual(host.readCount, 2)
    }

    func testSampleFansReadsOnlyFans() async {
        let host = SteppingHost()
        let actor = makeActor(host: host)

        let fans = await actor.sampleFans()

        XCTAssertEqual(fans.metric.value?.fans.map(\.rpm), [2500])
        XCTAssertEqual(host.readCount, 0)
    }

    func testConcurrentCallsDoNotOverlap() async {
        let host = SteppingHost()
        let actor = makeActor(host: host)

        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<20 {
                group.addTask { _ = await actor.sample(.cpu) }
            }
        }

        XCTAssertEqual(host.readCount, 20)
        XCTAssertEqual(host.peakConcurrency, 1)
    }

    func testChipIsReadableWithoutHoppingToTheActor() {
        XCTAssertEqual(makeActor(host: SteppingHost()).chip.coreTypes, [])
    }
}
