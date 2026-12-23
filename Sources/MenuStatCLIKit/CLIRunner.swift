import ArgumentParser
import Darwin
import Foundation
import MenuStatCore

final class CLIRunner {
    private let sampler: SystemSampler
    private let customOutput: ((String) -> Void)?

    init(sampler: SystemSampler = SystemSampler(), output: ((String) -> Void)? = nil) {
        self.sampler = sampler
        customOutput = output
    }

    func runDashboard(interval: Double) throws {
        try requireSupportedHardware()

        guard isatty(STDOUT_FILENO) == 1 else {
            output(CLIRenderer.plainSnapshot(snapshot: sample(instant: false)))
            return
        }

        let signals = try SignalPipe()
        defer { signals.close() }
        let terminal = TerminalControl(signalPipe: signals, frameOutput: customOutput)
        defer { terminal.restore() }

        let useColor = CLIRenderer.allowsColor(environment: ProcessInfo.processInfo.environment)
        let loop = DashboardLoop(
            console: terminal,
            intervalNanoseconds: UInt64((interval * 1_000_000_000).rounded()),
            prime: { self.sampler.prime() },
            sample: { self.sampler.sample() },
            render: { snapshot, width in
                CLIRenderer.dashboard(snapshot: snapshot, interval: interval, width: width, useBars: true, useColor: useColor)
            }
        )
        if let signal = loop.run() {
            throw ExitCode(128 + signal)
        }
    }

    func runSnapshot(json: Bool, instant: Bool) throws {
        try requireSupportedHardware()
        let snapshot = sample(instant: instant)
        try output(json ? CLIJSON.snapshot(snapshot) : CLIRenderer.plainSnapshot(snapshot: snapshot))
    }

    func runTop(sort: TopSort, limit: Int, json: Bool) throws {
        try requireSupportedHardware()
        let snapshot = sample(instant: false, subsystems: .apps)
        try output(json ? CLIJSON.top(snapshot, sort: sort, limit: limit) : CLIRenderer.top(snapshot: snapshot, sort: sort, limit: limit))
    }

    func runFans(json: Bool) throws {
        try requireSupportedHardware()
        let fans = sampler.sampleFans()
        try output(json ? CLIJSON.fans(fans) : CLIRenderer.fans(fans))
    }

    private func output(_ text: String) {
        if let customOutput {
            customOutput(text)
        } else {
            print(text)
        }
    }

    private func sample(instant: Bool, subsystems: TelemetrySubsystems = .all) -> SystemSnapshot {
        if !instant {
            sampler.prime(subsystems)
            Thread.sleep(forTimeInterval: Double(DashboardLoop.warmupNanoseconds) / 1_000_000_000)
        }
        return sampler.sample(subsystems)
    }

    private func requireSupportedHardware() throws {
        guard HardwareSupport.isAppleSiliconMac else {
            throw CLIError.unsupportedHardware
        }
    }
}

enum CLIError: Error, CustomStringConvertible {
    case unsupportedHardware

    var description: String {
        switch self {
        case .unsupportedHardware:
            HardwareSupport.unsupportedMessage
        }
    }
}
