import AppKit
import MenuStatCore
import SwiftUI
import XCTest
@testable import MenuStatApp

private actor ScriptedTelemetry: TelemetryProviding {
    private var snapshot = TestSnapshots.system()

    func prime(_ subsystems: TelemetrySubsystems) async {}
    func sample(_ subsystems: TelemetrySubsystems) async -> SystemSnapshot { snapshot }

    func use(_ snapshot: SystemSnapshot) {
        self.snapshot = snapshot
    }
}

@MainActor
final class StatusPanelControllerTests: XCTestCase {
    private let telemetry = ScriptedTelemetry()

    override func setUp() {
        super.setUp()
        MainActor.assumeIsolated {
            _ = NSApplication.shared
        }
    }

    private func makeStore() throws -> MenuStatStore {
        let preferences = try DisplayPreferences(defaults: makeIsolatedDefaults())
        preferences.refreshInterval = .live
        // A short real pause between samples, so the loop does not spin.
        let store = MenuStatStore(
            telemetry: telemetry,
            preferences: preferences,
            now: { TestSnapshots.updatedAt },
            sleep: { _, _ in try await Task.sleep(for: .milliseconds(10)) }
        )
        addTeardownBlock { @MainActor in store.stop() }
        return store
    }

    /// The defaults keep the tests from moving the focus of the machine they run on.
    private func makeController(
        store: MenuStatStore? = nil,
        activateApp: @escaping @MainActor () -> Void = {},
        deactivateApp: @escaping @MainActor () -> Void = {}
    ) throws -> StatusPanelController {
        try StatusPanelController(
            store: store ?? makeStore(),
            launchAtLogin: LaunchAtLoginController(service: FakeLoginItem()) {},
            activateApp: activateApp,
            deactivateApp: deactivateApp
        )
    }

    private func mouseDown(in window: NSWindow) throws -> NSEvent {
        try XCTUnwrap(NSEvent.mouseEvent(
            with: .leftMouseDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
            context: nil, eventNumber: 0, clickCount: 1, pressure: 1
        ))
    }

    private func waitUntil(_ condition: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async throws {
        for _ in 0..<500 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("Condition was not met", file: file, line: line)
    }

    func testNothingIsAllocatedBeforeLoad() throws {
        let controller = try makeController()

        XCTAssertNil(controller.panel)
        XCTAssertNil(controller.hostingController)
        XCTAssertEqual(controller.activeMonitorCount, 0)
    }

    func testUnloadReleasesThePanelAndItsMonitors() async throws {
        let controller = try makeController()
        weak var panel: NSPanel?
        weak var hostingController: NSHostingController<MenuStatPanelRoot>?

        autoreleasepool {
            controller.loadPanel()
            controller.hostingController?.view.layoutSubtreeIfNeeded()
            panel = controller.panel
            hostingController = controller.hostingController
            XCTAssertNotNil(panel)
            XCTAssertNotNil(hostingController)
            XCTAssertEqual(controller.activeMonitorCount, 2)
            controller.loadPanel()
            XCTAssertIdentical(controller.panel, panel)
            controller.unloadPanel()
        }

        XCTAssertNil(controller.panel)
        XCTAssertNil(controller.hostingController)
        XCTAssertEqual(controller.activeMonitorCount, 0)
        try await waitUntil { panel == nil && hostingController == nil }
    }

    func testDroppingALoadedControllerRemovesItsMonitors() async throws {
        let store = try makeStore()
        weak var released: StatusPanelController?
        weak var localMonitor: AnyObject?
        weak var globalMonitor: AnyObject?

        try autoreleasepool {
            let controller = try makeController(store: store)
            controller.loadPanel()
            released = controller
            XCTAssertEqual(controller.activeMonitorCount, 2)
            localMonitor = try XCTUnwrap(controller.monitors.first) as AnyObject
            globalMonitor = try XCTUnwrap(controller.monitors.last) as AnyObject
        }

        // AppKit holds a monitor's token until `removeMonitor`, so a released token was removed.
        try await waitUntil { released == nil && localMonitor == nil && globalMonitor == nil }
    }

    func testHideEndsPanelSampling() throws {
        let store = try makeStore()
        let controller = try makeController(store: store)
        store.setPanelVisible(true)
        controller.loadPanel()

        controller.hide()

        XCTAssertFalse(store.isPanelVisible)
        XCTAssertNil(controller.panel)
    }

    func testDroppingALoadedControllerEndsPanelSampling() async throws {
        let store = try makeStore()
        weak var released: StatusPanelController?

        try autoreleasepool {
            let controller = try makeController(store: store)
            store.setPanelVisible(true)
            controller.loadPanel()
            released = controller
        }

        try await waitUntil { released == nil && !store.isPanelVisible }
    }

    /// A non-activating panel does not take the keyboard from the active app.
    func testPanelIsAnActivatingPanelThatCanBecomeKey() throws {
        let controller = try makeController()
        controller.loadPanel()
        defer { controller.unloadPanel() }
        let panel = try XCTUnwrap(controller.panel)

        XCTAssertFalse(panel.styleMask.contains(.nonactivatingPanel))
        XCTAssertTrue(panel.canBecomeKey)
    }

    func testEscapeKeyClosesThePanelAndReturnsTheFocus() throws {
        let store = try makeStore()
        var deactivations = 0
        let controller = try makeController(store: store, deactivateApp: { deactivations += 1 })
        store.setPanelVisible(true)
        controller.loadPanel()
        let panel = try XCTUnwrap(controller.panel)
        let escape = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber,
            context: nil, characters: "\u{1B}", charactersIgnoringModifiers: "\u{1B}", isARepeat: false, keyCode: 53
        ))

        panel.sendEvent(escape)

        XCTAssertNil(controller.panel)
        XCTAssertFalse(store.isPanelVisible)
        XCTAssertEqual(deactivations, 1)
    }

    func testStatusItemToggleTakesTheFocusAndReturnsIt() throws {
        var activations = 0
        var deactivations = 0
        let controller = try makeController { activations += 1 } deactivateApp: { deactivations += 1 }
        defer { controller.unloadPanel() }

        controller.toggle(relativeTo: nil)

        XCTAssertNotNil(controller.panel)
        XCTAssertEqual(activations, 1)
        XCTAssertEqual(deactivations, 0)

        controller.toggle(relativeTo: nil)

        XCTAssertNil(controller.panel)
        XCTAssertEqual(activations, 1)
        XCTAssertEqual(deactivations, 1)
    }

    func testDismissalsFromOutsideTheAppLeaveTheFocusAlone() throws {
        let store = try makeStore()
        var deactivations = 0
        let controller = try makeController(store: store, deactivateApp: { deactivations += 1 })
        let resign = { NotificationCenter.default.post(name: NSApplication.didResignActiveNotification, object: NSApp) }

        for dismiss in [{ controller.hide() }, resign] {
            controller.show(relativeTo: nil)
            XCTAssertTrue(store.isPanelVisible)

            dismiss()

            XCTAssertNil(controller.panel)
            XCTAssertFalse(store.isPanelVisible)
        }
        XCTAssertEqual(deactivations, 0)

        // An unloaded controller no longer observes the app.
        store.setPanelVisible(true)
        resign()
        XCTAssertTrue(store.isPanelVisible)
    }

    func testReturnFocusIfUnloadedOnlyDeactivatesWhenNoPanelIsOpen() throws {
        var deactivations = 0
        let controller = try makeController(deactivateApp: { deactivations += 1 })

        controller.loadPanel()
        controller.returnFocusIfUnloaded()
        XCTAssertEqual(deactivations, 0)

        controller.unloadPanel()
        controller.returnFocusIfUnloaded()
        XCTAssertEqual(deactivations, 1)
    }

    func testCancelOperationClosesThePanel() throws {
        let controller = try makeController()
        controller.loadPanel()

        controller.panel?.cancelOperation(nil)

        XCTAssertNil(controller.panel)
    }

    func testClickInAnotherOwnWindowKeepsThePanelAndClickOutsideTheAppClosesIt() throws {
        let controller = try makeController()
        controller.loadPanel()
        defer { controller.unloadPanel() }
        let panel = try XCTUnwrap(controller.panel)
        // As the settings popover: a second window of this app, beyond the panel frame.
        let popover = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 100, height: 100), styleMask: [.borderless], backing: .buffered, defer: false
        )
        popover.isReleasedWhenClosed = false
        panel.addChildWindow(popover, ordered: .above)
        defer { panel.removeChildWindow(popover) }
        let click = try mouseDown(in: popover)
        XCTAssertIdentical(click.window, popover)

        controller.handleLocalClick(click)
        XCTAssertNotNil(controller.panel)

        controller.handleGlobalClick(at: NSPoint(x: panel.frame.midX, y: panel.frame.midY), type: .leftMouseDown)
        XCTAssertNotNil(controller.panel)

        controller.handleGlobalClick(at: NSPoint(x: panel.frame.maxX + 50, y: panel.frame.maxY + 50), type: .leftMouseDown)
        XCTAssertNil(controller.panel)
    }

    func testCommandNumberSelectsASection() async throws {
        let store = try makeStore()
        let controller = try makeController(store: store)
        controller.loadPanel()
        defer { controller.unloadPanel() }
        let panel = try XCTUnwrap(controller.panel)
        panel.contentView?.layoutSubtreeIfNeeded()
        let commandFive = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [.command], timestamp: 0, windowNumber: panel.windowNumber,
            context: nil, characters: "5", charactersIgnoringModifiers: "5", isARepeat: false, keyCode: 23
        ))

        XCTAssertTrue(panel.performKeyEquivalent(with: commandFive))

        try await waitUntil { store.preferences.selectedSection == .fans }
    }

    func testControlClickAndRightClickOpenTheMenu() {
        XCTAssertTrue(MenuStatAppDelegate.isMenuClick(type: .rightMouseUp, modifiers: []))
        XCTAssertTrue(MenuStatAppDelegate.isMenuClick(type: .leftMouseUp, modifiers: [.control]))
        XCTAssertTrue(MenuStatAppDelegate.isMenuClick(type: .leftMouseUp, modifiers: [.control, .capsLock]))
        XCTAssertFalse(MenuStatAppDelegate.isMenuClick(type: .leftMouseUp, modifiers: []))
        XCTAssertFalse(MenuStatAppDelegate.isMenuClick(type: .leftMouseUp, modifiers: [.command]))
    }

    func testNewSamplesUpdateTheSameHostingController() async throws {
        let store = try makeStore()
        let controller = try makeController(store: store)
        controller.loadPanel()
        defer { controller.unloadPanel() }
        let hosting = try XCTUnwrap(controller.hostingController)
        let empty = try render(hosting.view)

        store.start()
        try await waitUntil { store.snapshot.cpu.value != nil }
        try await waitUntil { (try? self.render(hosting.view)) != empty }
        let first = try render(hosting.view)

        await telemetry.use(TestSnapshots.system(cpu: .notSampled, memory: .notSampled))
        try await waitUntil { store.snapshot.cpu.value == nil }
        try await waitUntil { (try? self.render(hosting.view)) != first }

        XCTAssertIdentical(controller.hostingController, hosting)
    }

    private func render(_ view: NSView) throws -> Data {
        view.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        return try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
    }
}
