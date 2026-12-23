import AppKit
import MenuStatCore
import SwiftUI
import XCTest
@testable import MenuStatApp

private struct FixtureTelemetry: TelemetryProviding {
    func prime(_ subsystems: TelemetrySubsystems) async {}
    func sample(_ subsystems: TelemetrySubsystems) async -> SystemSnapshot { TestSnapshots.system() }
}

@MainActor
final class MenuStatPanelRenderingTests: XCTestCase {
    private static let fullSize = PanelLayout.maximumSize
    /// The height on a 1280x800 display with a Dock.
    private static let compactSize = CGSize(width: 640, height: 681)
    private static let appearances: [NSAppearance.Name] = [.aqua, .darkAqua]

    private let launchAtLogin = LaunchAtLoginController(service: FakeLoginItem()) {}

    override func setUp() {
        super.setUp()
        MainActor.assumeIsolated {
            _ = NSApplication.shared
        }
    }

    private func makePreferences(section: MetricKind = .cpu) throws -> DisplayPreferences {
        let preferences = try DisplayPreferences(defaults: makeIsolatedDefaults())
        preferences.selectedSection = section
        return preferences
    }

    private func panel(
        _ snapshot: SystemSnapshot, section: MetricKind = .cpu, size: CGSize = fullSize,
        histories: MetricHistories = TestSnapshots.histories()
    ) throws -> some View {
        try MenuStatPanelView(
            snapshot: snapshot,
            histories: histories,
            preferences: makePreferences(section: section),
            launchAtLogin: launchAtLogin
        )
        .frame(width: size.width, height: size.height)
    }

    /// Renders in Light and Dark and checks that each image has content on the canvas of that appearance.
    private func assertRenders(
        _ view: some View, size: CGSize = fullSize, file: StaticString = #filePath, line: UInt = #line
    ) throws {
        for appearance in Self.appearances {
            let bitmap = try render(view, size: size, appearance: appearance)
            XCTAssertGreaterThan(
                try contentPixels(in: bitmap, appearance: appearance), 300,
                "Blank in \(appearance.rawValue)", file: file, line: line
            )
        }
    }

    func testPanelRootFillsThePanelInBothAppearances() async throws {
        let preferences = try makePreferences()
        let clock = TestClock()
        let store = MenuStatStore(telemetry: FixtureTelemetry(), preferences: preferences, now: { clock.now })
        store.start()
        for _ in 0..<500 where store.snapshot.cpu.value == nil {
            try await Task.sleep(for: .milliseconds(10))
        }
        store.stop()
        XCTAssertNotNil(store.snapshot.cpu.value)
        let root = MenuStatPanelRoot(store: store, launchAtLogin: launchAtLogin)
        let size = Self.fullSize

        for appearance in Self.appearances {
            let bitmap = try render(root, size: size, appearance: appearance)
            XCTAssertEqual(bitmap.size, size)
            // The padding shows the canvas, so the root reaches both edges.
            let canvas = try canvasColor(appearance)
            for x in [6, bitmap.pixelsWide - 7] {
                let color = try XCTUnwrap(pixel(bitmap, x: x, y: bitmap.pixelsHigh / 2))
                XCTAssertLessThan(distance(color, canvas), 0.03, "Canvas at x \(x) in \(appearance.rawValue)")
            }
            XCTAssertGreaterThan(try contentPixels(in: bitmap, appearance: appearance), 1000)
        }
    }

    func testNewestReadingDateIgnoresFailedReads() {
        let old = TestSnapshots.updatedAt
        let failed = Metric<CPUSnapshot>(.unavailable(reason: "No baseline"), updatedAt: old)
        func snapshot(memory: Metric<MemorySnapshot>) -> SystemSnapshot {
            SystemSnapshot(
                chip: SystemSnapshot.empty.chip, cpu: failed, memory: memory, pressure: .notSampled, gpu: .notSampled,
                fans: .notSampled, fanDiagnostics: .none, apps: .notSampled, uptime: .notSampled, updatedAt: old
            )
        }

        XCTAssertNil(snapshot(memory: .notSampled).newestReadingDate)
        let memory = TestSnapshots.system().memory
        XCTAssertNotNil(memory.updatedAt)
        XCTAssertEqual(snapshot(memory: memory).newestReadingDate, memory.updatedAt)
    }

    func testEverySectionRenders() throws {
        for section in MetricKind.allCases {
            try assertRenders(panel(TestSnapshots.system(), section: section))
            try assertRenders(panel(.empty, section: section, histories: MetricHistories()))
        }
    }

    func testThirtyTwoCoresRenderAsWrappedGrids() throws {
        let cpu = TestSnapshots.cpu(performance: 24, efficiency: 8)
        try assertRenders(panel(TestSnapshots.system(cpu: TestSnapshots.available(cpu))))
    }

    func testPartialGPURenders() throws {
        let gpu = GPUSnapshot(
            utilization: nil, rendererUtilization: 0.42, tilerUtilization: nil, memoryBytes: nil, coreCount: nil, model: nil
        )
        try assertRenders(panel(TestSnapshots.system(gpu: TestSnapshots.available(gpu)), section: .gpu))
    }

    func testAppsBelowOnePercentAndDuplicateNamesRender() throws {
        let apps = (0..<3).map { index in
            AppUsage(
                id: "exec:\(index)", name: "node", path: "/opt/example/\(index)/bin/node", processCount: 1,
                cpuPercent: 0.4 / Double(index + 1), memoryBytes: 1_000_000, impactScore: 0.4
            )
        }
        let usage = AppUsageSnapshot(
            topCPU: apps, topMemory: apps, topImpact: apps,
            visibility: ProcessVisibility(accessibleProcessCount: 3, inaccessibleProcessCount: 1), cpuWindow: 1
        )
        try assertRenders(panel(TestSnapshots.system(apps: TestSnapshots.available(usage))))
    }

    func testCompactHeightRenders() throws {
        try assertRenders(panel(TestSnapshots.system(), size: Self.compactSize), size: Self.compactSize)
    }

    func testSettingsViewRenders() throws {
        let service = FakeLoginItem()
        service.status = .requiresApproval
        let preferences = try makePreferences()
        for section in MetricKind.allCases where section != .cpu {
            preferences.setVisible(false, for: section)
        }
        let size = CGSize(width: SettingsView.width, height: 420)
        let settings = SettingsView(preferences: preferences, launchAtLogin: LaunchAtLoginController(service: service) {})
            .frame(width: size.width, height: size.height, alignment: .top)
            .background(Theme.canvas)

        try assertRenders(settings, size: size)
    }

    func testWritesScreenshotsWhenRequested() throws {
        let path = ProcessInfo.processInfo.environment["MENUSTAT_PANEL_SCREENSHOT_PATH"] ?? ""
        guard !path.isEmpty else { return }

        let dark = URL(fileURLWithPath: path)
        let light = dark.deletingPathExtension().path + "-light.png"
        let view = try panel(TestSnapshots.showcase())
        try FileManager.default.createDirectory(at: dark.deletingLastPathComponent(), withIntermediateDirectories: true)
        for (appearance, url) in [(NSAppearance.Name.darkAqua, dark), (.aqua, URL(fileURLWithPath: light))] {
            let bitmap = try render(view, size: Self.fullSize, appearance: appearance)
            try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: url)
        }
    }

    private func render(_ view: some View, size: CGSize, appearance: NSAppearance.Name) throws -> NSBitmapImageRep {
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(origin: .zero, size: size)
        host.wantsLayer = true

        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: appearance)
        window.contentView = host
        window.layoutIfNeeded()
        host.layoutSubtreeIfNeeded()

        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        window.contentView = nil
        return bitmap
    }

    private func canvasColor(_ appearance: NSAppearance.Name) throws -> NSColor {
        var color: NSColor?
        try XCTUnwrap(NSAppearance(named: appearance)).performAsCurrentDrawingAppearance {
            color = Theme.canvas.nsColor.usingColorSpace(.sRGB)
        }
        return try XCTUnwrap(color)
    }

    /// `colorAt` labels the raw components as calibrated RGB, so they are read in the color space of the bitmap.
    private func pixel(_ bitmap: NSBitmapImageRep, x: Int, y: Int) -> NSColor? {
        guard let raw = bitmap.colorAt(x: x, y: y) else { return nil }
        var components = [raw.redComponent, raw.greenComponent, raw.blueComponent, raw.alphaComponent]
        return NSColor(colorSpace: bitmap.colorSpace, components: &components, count: components.count).usingColorSpace(.sRGB)
    }

    private func distance(_ first: NSColor, _ second: NSColor) -> Double {
        max(
            abs(first.redComponent - second.redComponent),
            abs(first.greenComponent - second.greenComponent),
            abs(first.blueComponent - second.blueComponent)
        )
    }

    /// Opaque pixels, on a 4-pixel grid, that are not the canvas color.
    private func contentPixels(in bitmap: NSBitmapImageRep, appearance: NSAppearance.Name) throws -> Int {
        let canvas = try canvasColor(appearance)
        var count = 0
        for x in stride(from: 0, to: bitmap.pixelsWide, by: 4) {
            for y in stride(from: 0, to: bitmap.pixelsHigh, by: 4) {
                guard let color = pixel(bitmap, x: x, y: y), color.alphaComponent > 0.2 else { continue }
                if distance(color, canvas) > 0.03 { count += 1 }
            }
        }
        return count
    }
}
