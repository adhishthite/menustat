import Darwin
import MenuStatCore
import XCTest
@testable import MenuStatCLIKit

final class DashboardLoopTests: XCTestCase {
    func testPrimesOnceAndSamplesOncePerDeadlineWithoutDrift() {
        let console = TestDashboardConsole([.deadline, .deadline, .deadline, .key(UInt8(ascii: "q"))])
        let loop = makeLoop(console, sampleDuration: 100_000_000)

        XCTAssertNil(loop.run())
        XCTAssertEqual(console.deadlines, [250_000_000, 750_000_000, 1_250_000_000, 1_750_000_000])
        XCTAssertEqual(console.calls, [.begin, .prime, .sample, .draw, .sample, .draw, .sample, .draw])
    }

    func testOverrunSkipsMissedDeadlinesWithoutBursting() {
        let console = TestDashboardConsole([.deadline, .deadline, .key(UInt8(ascii: "q"))])
        let loop = makeLoop(console, sampleDuration: 1_000_000_000)

        XCTAssertNil(loop.run())
        XCTAssertEqual(console.deadlines, [250_000_000, 1_750_000_000, 3_250_000_000])
        XCTAssertEqual(console.calls, [.begin, .prime, .sample, .draw, .sample, .draw])
    }

    func testEitherQuitKeyWorksDuringWarmup() {
        for key in [UInt8(ascii: "q"), UInt8(ascii: "Q")] {
            let console = TestDashboardConsole([.key(key)])

            XCTAssertNil(makeLoop(console).run())
            XCTAssertEqual(console.deadlines, [250_000_000])
            XCTAssertEqual(console.calls, [.begin, .prime])
        }
    }

    func testResizeRedrawsLastSnapshotAtNewWidth() {
        let console = TestDashboardConsole([.signal(SIGWINCH), .deadline, .signal(SIGWINCH), .key(UInt8(ascii: "q"))])

        XCTAssertNil(makeLoop(console).run())
        XCTAssertEqual(console.calls, [.begin, .prime, .sample, .draw, .draw])
        XCTAssertEqual(console.frames, ["90 sample 1", "100 sample 1"])
        XCTAssertEqual(console.deadlines, [250_000_000, 250_000_000, 750_000_000, 750_000_000])
    }

    func testSuspendPrimesAgainAndRestartsWarmupAfterResume() {
        let console = TestDashboardConsole([.deadline, .signal(SIGTSTP), .deadline, .key(UInt8(ascii: "Q"))])

        XCTAssertNil(makeLoop(console).run())
        XCTAssertEqual(console.calls, [.begin, .prime, .sample, .draw, .suspend, .prime, .sample, .draw])
        XCTAssertEqual(console.deadlines, [250_000_000, 750_000_000, 10_500_000_000, 11_000_000_000])
    }

    func testReturnsExactTerminationSignal() {
        for signal in [SIGINT, SIGTERM, SIGQUIT, SIGHUP] {
            let console = TestDashboardConsole([.signal(signal)])

            XCTAssertEqual(makeLoop(console).run(), signal)
            XCTAssertEqual(console.calls, [.begin, .prime])
        }
    }

    private func makeLoop(_ console: TestDashboardConsole, sampleDuration: UInt64 = 0) -> DashboardLoop {
        var sampleNumber = 0
        return DashboardLoop(
            console: console,
            intervalNanoseconds: 500_000_000,
            prime: { console.calls.append(.prime) },
            sample: {
                console.calls.append(.sample)
                console.time += sampleDuration
                sampleNumber += 1
                let sample = TestSnapshots.system()
                return SystemSnapshot(
                    chip: sample.chip, cpu: sample.cpu, memory: sample.memory, pressure: sample.pressure,
                    gpu: sample.gpu, fans: sample.fans, fanDiagnostics: sample.fanDiagnostics, apps: sample.apps,
                    uptime: sample.uptime, updatedAt: Date(timeIntervalSince1970: Double(sampleNumber))
                )
            },
            render: { snapshot, width in "\(width) sample \(Int(snapshot.updatedAt.timeIntervalSince1970))" }
        )
    }
}

private final class TestDashboardConsole: DashboardConsole {
    enum Call: Equatable {
        case begin, prime, sample, draw, restore, suspend
    }

    var width = 80
    var time: UInt64 = 0
    var calls: [Call] = []
    var deadlines: [UInt64] = []
    var frames: [String] = []
    private var events: ArraySlice<TerminalEvent>

    init(_ events: [TerminalEvent]) {
        self.events = events[...]
    }

    func now() -> UInt64 { time }
    func begin() { calls.append(.begin) }
    func restore() { calls.append(.restore) }

    func draw(_ frame: String) {
        calls.append(.draw)
        frames.append(frame)
    }

    func suspend() {
        calls.append(.suspend)
        time += 10_000_000_000
    }

    func nextEvent(deadline: UInt64) -> TerminalEvent {
        deadlines.append(deadline)
        guard let event = events.popFirst() else {
            XCTFail("Unexpected wait at \(deadline)")
            return .key(UInt8(ascii: "q"))
        }
        switch event {
        case .deadline: time = max(time, deadline)
        case .signal(SIGWINCH): width += 10
        default: break
        }
        return event
    }
}
