import Darwin
import Foundation
import XCTest
@testable import MenuStatCore

final class TelemetryIntegrationTests: XCTestCase {
    override func setUpWithError() throws {
        try XCTSkipUnless(HardwareSupport.isAppleSiliconMac, "These live telemetry checks require Apple Silicon.")
    }

    func testProcessCPUTracksGetrusageForOneBusyThread() throws {
        let time = LiveTimeSource()
        let collector = ProcessUsageCollector(
            inspector: SelfProcessInspector(), time: time, totalMemory: ProcessInfo.processInfo.physicalMemory
        )
        let start = time.uptimeNanoseconds()
        let startCPU = try processCPUSeconds()
        collector.prime()

        let threadStart = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        while clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - threadStart < 500_000_000 {}

        let measured = collector.sample()
        let endCPU = try processCPUSeconds()
        let end = time.uptimeNanoseconds()
        let expectedPercent = (endCPU - startCPU) * 100 / (Double(end - start) / 1_000_000_000)
        let actualPercent = try XCTUnwrap(measured.value?.topCPU.first?.cpuPercent)
        XCTAssertEqual(measured.value?.visibility.accessibleProcessCount, 1)
        XCTAssertEqual(actualPercent, expectedPercent, accuracy: 10)
        if expectedPercent > 50 {
            XCTAssertGreaterThan(actualPercent, 50)
        }
    }

    func testLiveMemoryCountersAgainstVMStatAndSysctl() throws {
        let sampler = SystemSampler()
        let before = try XCTUnwrap(sampler.sampleMemory().value)
        let vmStat = try commandText("/usr/bin/vm_stat")
        let swapBytes = try command("/usr/sbin/sysctl", ["-b", "vm.swapusage"])
        let after = try XCTUnwrap(sampler.sampleMemory().value)

        let pageSize = try XCTUnwrap(
            vmStat.components(separatedBy: "page size of ").last?
                .split(separator: " ").first.flatMap { UInt64($0) }
        )
        XCTAssertEqual(before.pageSize, pageSize)
        XCTAssertEqual(after.pageSize, pageSize)
        let counters = vmStatCounters(vmStat)
        let anonymous = try XCTUnwrap(counters["Anonymous pages"])
        let purgeable = try XCTUnwrap(counters["Pages purgeable"])
        let fileBacked = try XCTUnwrap(counters["File-backed pages"])
        let appPages = anonymous - min(anonymous, purgeable)
        let metrics = try [
            ("wired", XCTUnwrap(counters["Pages wired down"]), before.wired, after.wired),
            ("compressed", XCTUnwrap(counters["Pages occupied by compressor"]), before.compressed, after.compressed),
            ("free", XCTUnwrap(counters["Pages free"]), before.free, after.free),
            ("app memory", appPages, before.appMemory, after.appMemory),
            ("cached files", fileBacked + purgeable, before.cachedFiles, after.cachedFiles)
        ]
        let tolerance: UInt64 = 256 * 1024 * 1024
        for (name, pages, first, second) in metrics {
            let expected = pages * pageSize
            XCTAssertGreaterThanOrEqual(expected + tolerance, min(first, second), name)
            XCTAssertLessThanOrEqual(expected, max(first, second) + tolerance, name)
        }

        let total = try XCTUnwrap(UInt64(sysctlText("hw.memsize")))
        XCTAssertEqual(before.total, total)
        XCTAssertEqual(after.total, total)

        _ = try XCTUnwrap(swapBytes.count == MemoryLayout<xsw_usage>.size ? swapBytes : nil)
        let swap = swapBytes.withUnsafeBytes { $0.loadUnaligned(as: xsw_usage.self) }
        let firstSwap = try XCTUnwrap(before.swap)
        let secondSwap = try XCTUnwrap(after.swap)
        let swapTolerance: UInt64 = 64 * 1024 * 1024
        for (name, expected, first, second) in [
            ("swap total", swap.xsu_total, firstSwap.total, secondSwap.total),
            ("swap used", swap.xsu_used, firstSwap.used, secondSwap.used)
        ] {
            XCTAssertGreaterThanOrEqual(expected + swapTolerance, min(first, second), name)
            XCTAssertLessThanOrEqual(expected, max(first, second) + swapTolerance, name)
        }
    }

    func testLivePressureMatchesKernelSysctl() throws {
        let sampler = SystemSampler()
        let key = "kern.memorystatus_vm_pressure_level"
        let before = try XCTUnwrap(Int(sysctlText(key)))
        let pressure = sampler.samplePressure()
        let after = try XCTUnwrap(Int(sysctlText(key)))
        let measured = try XCTUnwrap(pressure.value)
        XCTAssertTrue([before, after].contains(measured.rawValue))
    }

    func testFiftySamplesDoNotLeakMachHostSendRights() {
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }

        func sendRights() -> mach_port_urefs_t {
            var count: mach_port_urefs_t = 0
            XCTAssertEqual(mach_port_get_refs(mach_task_self_, host, MACH_PORT_RIGHT_SEND, &count), KERN_SUCCESS)
            return count
        }

        let baseline = sendRights()
        do {
            let sampler = SystemSampler()
            let before = sendRights()
            XCTAssertGreaterThan(before, baseline)
            for _ in 0..<50 {
                _ = sampler.sample(.all.subtracting(.apps))
            }
            withExtendedLifetime(sampler) {
                XCTAssertEqual(sendRights(), before)
            }
        }
        XCTAssertEqual(sendRights(), baseline)
    }

    func testPrimedSamplerProducesPerCoreValuesAndHandlesOptionalHardware() throws {
        let sampler = SystemSampler()
        sampler.prime()
        Thread.sleep(forTimeInterval: 0.25)
        let snapshot = sampler.sample()
        let cpu = try XCTUnwrap(snapshot.cpu.value)
        let visibility = try XCTUnwrap(snapshot.apps.value?.visibility)

        XCTAssertEqual(cpu.perCore.count, ProcessInfo.processInfo.processorCount)
        XCTAssertNotNil(cpu.busiestCore)
        XCTAssertTrue(cpu.coreTypes.isEmpty || cpu.coreTypes.count == cpu.perCore.count)
        XCTAssertGreaterThan(visibility.accessibleProcessCount, 0)
        XCTAssertGreaterThanOrEqual(visibility.totalProcessCount, visibility.accessibleProcessCount)
        if let gpu = snapshot.gpu.value {
            XCTAssertTrue([gpu.utilization, gpu.rendererUtilization, gpu.tilerUtilization].contains { $0 != nil })
        } else {
            XCTAssertNotNil(snapshot.gpu.unavailableReason)
        }
        if let fans = snapshot.fans.value {
            XCTAssertFalse(fans.fans.isEmpty)
            XCTAssertTrue(snapshot.fanDiagnostics.attemptedKeys.contains("FNum"))
        } else {
            XCTAssertNotNil(snapshot.fans.unavailableReason)
        }
    }

    func testLiveUptimeAgainstBootTimeAndMachClocks() throws {
        let bootBytes = try command("/usr/sbin/sysctl", ["-b", "kern.boottime"])
        _ = try XCTUnwrap(bootBytes.count == MemoryLayout<timeval>.size ? bootBytes : nil)
        let boot = bootBytes.withUnsafeBytes { $0.loadUnaligned(as: timeval.self) }
        let uptime = try XCTUnwrap(SystemSampler().sampleUptime().value)
        let expectedSinceBoot = Date().timeIntervalSince1970 - Double(boot.tv_sec) - Double(boot.tv_usec) / 1_000_000
        let timebase = MachTimebase.current()
        let awake = Double(timebase.nanoseconds(fromTicks: mach_absolute_time())) / 1_000_000_000
        let continuous = Double(timebase.nanoseconds(fromTicks: mach_continuous_time())) / 1_000_000_000

        XCTAssertGreaterThan(uptime.sinceBoot, 0)
        XCTAssertGreaterThan(uptime.awake, 0)
        XCTAssertEqual(uptime.sinceBoot, expectedSinceBoot, accuracy: 60)
        XCTAssertEqual(uptime.awake, awake, accuracy: 60)
        XCTAssertLessThanOrEqual(uptime.awake, continuous + 60)
    }

    private func vmStatCounters(_ output: String) -> [String: UInt64] {
        var counters: [String: UInt64] = [:]
        for line in output.split(separator: "\n") {
            let parts = line.split(separator: ":", maxSplits: 1)
            guard parts.count == 2, let pages = UInt64(parts[1].trimmingCharacters(in: CharacterSet(charactersIn: " ."))) else {
                continue
            }
            counters[String(parts[0])] = pages
        }
        return counters
    }

    private func processCPUSeconds() throws -> Double {
        var usage = rusage()
        try XCTUnwrap(getrusage(RUSAGE_SELF, &usage) == 0 ? () : nil, "getrusage failed")
        return Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec)
            + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1_000_000
    }

    private func sysctlText(_ name: String) throws -> String {
        try commandText("/usr/sbin/sysctl", ["-n", name]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func commandText(_ executable: String, _ arguments: [String] = []) throws -> String {
        try XCTUnwrap(String(bytes: command(executable, arguments), encoding: .utf8))
    }

    private func command(_ executable: String, _ arguments: [String] = []) throws -> Data {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = output
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return try XCTUnwrap(process.terminationStatus == 0 ? data : nil, "\(executable) exited with \(process.terminationStatus)")
    }
}

private struct SelfProcessInspector: ProcessInspecting {
    private let live = LiveProcessInspector()

    func processIDs() throws(TelemetryError) -> [pid_t] { [getpid()] }
    func read(_ pid: pid_t) -> ProcessReadResult { live.read(pid) }
    func executablePath(_ pid: pid_t) -> String? { live.executablePath(pid) }
    func processName(_ pid: pid_t) -> String? { live.processName(pid) }
}
