import AppKit
import SwiftUI

/// Owns the details panel. The window, its views, the mouse monitors and the resign observer exist only
/// while it is loaded, so a closed panel holds no backing store and sees no clicks.
@MainActor
final class StatusPanelController {
    private(set) var panel: NSPanel?
    private(set) var hostingController: NSHostingController<MenuStatPanelRoot>?
    private let store: MenuStatStore
    private let launchAtLogin: LaunchAtLoginController
    private let activateApp: @MainActor () -> Void
    private let deactivateApp: @MainActor () -> Void
    private(set) var monitors: [Any] = []
    private var resignObserver: (any NSObjectProtocol)?
    private weak var statusButton: NSStatusBarButton?
    /// A mouse-down on the status button while the panel is open means that its mouse-up closes the panel.
    private var closesOnStatusItemClick = false
    private static let fallbackScreenFrame = NSRect(x: 0, y: 0, width: 900, height: 700)

    var activeMonitorCount: Int { monitors.count }

    init(
        store: MenuStatStore,
        launchAtLogin: LaunchAtLoginController,
        activateApp: @escaping @MainActor () -> Void = { NSApp.activate(ignoringOtherApps: true) },
        deactivateApp: @escaping @MainActor () -> Void = { if NSApp.isActive { NSApp.hide(nil) } }
    ) {
        self.store = store
        self.launchAtLogin = launchAtLogin
        self.activateApp = activateApp
        self.deactivateApp = deactivateApp
    }

    /// AppKit keeps monitors and visible windows alive, so a dropped controller must remove its own.
    isolated deinit {
        if panel != nil {
            store.setPanelVisible(false)
        }
        unloadPanel()
    }

    func toggle(relativeTo button: NSStatusBarButton?) {
        if closesOnStatusItemClick || panel?.isVisible == true {
            hide(returnFocus: true)
        } else {
            show(relativeTo: button)
        }
    }

    func show(relativeTo button: NSStatusBarButton?) {
        closesOnStatusItemClick = false
        statusButton = button
        store.setPanelVisible(true)
        loadPanel()
        guard let panel else { return }
        panel.setFrame(panelFrame(), display: true)
        // The panel receives keys only when the app is active.
        activateApp()
        panel.makeKeyAndOrderFront(nil)
        panel.orderFrontRegardless()
    }

    /// `returnFocus` is only for a dismissal made inside the app, such as Escape. Otherwise the user
    /// already chose where the focus goes.
    func hide(returnFocus: Bool = false) {
        closesOnStatusItemClick = false
        store.setPanelVisible(false)
        unloadPanel()
        if returnFocus {
            deactivateApp()
        }
    }

    /// Returns focus after a menu or modal alert finishes if no panel replaced it.
    func returnFocusIfUnloaded() {
        if panel == nil {
            deactivateApp()
        }
    }

    func loadPanel() {
        guard panel == nil else { return }

        let frame = NSRect(origin: .zero, size: PanelLayout.maximumSize)
        let hosting = NSHostingController(rootView: MenuStatPanelRoot(store: store, launchAtLogin: launchAtLogin))
        // The screen decides the size, not the content.
        hosting.sizingOptions = []
        hosting.view.frame = frame

        let panel = MenuStatStatusPanel(
            contentRect: frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: true
        )
        panel.onCancel = { [weak self] in self?.hide(returnFocus: true) }
        panel.contentViewController = hosting
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.hidesOnDeactivate = false

        hostingController = hosting
        self.panel = panel
        installMonitors()
    }

    func unloadPanel() {
        for monitor in monitors {
            NSEvent.removeMonitor(monitor)
        }
        monitors = []
        if let resignObserver {
            NotificationCenter.default.removeObserver(resignObserver)
        }
        resignObserver = nil

        panel?.orderOut(nil)
        panel?.contentViewController = nil
        panel?.contentView = nil
        panel?.close()
        panel = nil
        hostingController = nil
    }

    private func installMonitors() {
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown]
        let local = NSEvent.addLocalMonitorForEvents(matching: clicks) { [weak self] event in
            self?.handleLocalClick(event)
            return event
        }
        let global = NSEvent.addGlobalMonitorForEvents(matching: clicks) { [weak self] event in
            self?.handleGlobalClick(at: NSEvent.mouseLocation, type: event.type)
        }
        monitors = [local, global].compactMap(\.self)
        // A keyboard app switch makes no click. AppKit posts this on the main thread.
        resignObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification, object: NSApplication.shared, queue: nil
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.hide()
            }
        }
    }

    /// A click in one of the app's own windows, such as the settings popover, never closes the panel.
    /// The status button still has to know about it, to toggle on mouse-up.
    func handleLocalClick(_ event: NSEvent) {
        guard let window = event.window, window === statusButton?.window else { return }
        closesOnStatusItemClick = event.type == .leftMouseDown
    }

    /// A click in another app.
    func handleGlobalClick(at point: NSPoint, type: NSEvent.EventType) {
        guard let panel, !panel.frame.contains(point) else { return }
        if statusButtonFrameOnScreen()?.insetBy(dx: -6, dy: -6).contains(point) == true {
            closesOnStatusItemClick = type == .leftMouseDown
            return
        }
        hide()
    }

    private func panelFrame() -> NSRect {
        let screen = statusButton?.window?.screen ?? NSScreen.main
        return PanelLayout.frame(
            anchor: statusButtonFrameOnScreen(),
            visibleFrame: screen?.visibleFrame ?? Self.fallbackScreenFrame
        )
    }

    private func statusButtonFrameOnScreen() -> NSRect? {
        guard let button = statusButton, let window = button.window else { return nil }
        return window.convertToScreen(button.convert(button.bounds, to: nil))
    }
}

private final class MenuStatStatusPanel: NSPanel {
    private static let escapeKeyCode: UInt16 = 53
    var onCancel: (() -> Void)?

    override var canBecomeKey: Bool {
        true
    }

    override var canBecomeMain: Bool {
        false
    }

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }

    /// Escape arrives here when no view turned it into `cancelOperation`.
    override func keyDown(with event: NSEvent) {
        if event.keyCode == Self.escapeKeyCode {
            cancelOperation(nil)
        } else {
            super.keyDown(with: event)
        }
    }
}
