import AppKit
import MenuStatCore
import Observation

@MainActor private var retainedAppDelegate: MenuStatAppDelegate?

@main
@MainActor
struct MenuStatApp {
    static func main() {
        guard HardwareSupport.isAppleSiliconMac else {
            showAlertAndQuit(
                title: HardwareSupport.unsupportedTitle,
                message: HardwareSupport.unsupportedMessage,
                style: .critical,
                exitCode: 1
            )
        }

        if let other = SingleInstance.otherInstance(
            bundleIdentifier: Bundle.main.bundleIdentifier,
            currentProcessIdentifier: getpid(),
            running: SingleInstance.runningApplications
        ) {
            showAlertAndQuit(
                title: "MenuStat is already running",
                message: "Quit the running copy first. It is at \(other.bundlePath ?? "an unknown location").",
                style: .warning,
                exitCode: 0
            )
        }

        let app = NSApplication.shared
        let delegate = MenuStatAppDelegate()
        retainedAppDelegate = delegate
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

/// For a condition that stops the launch.
@MainActor
private func showAlertAndQuit(title: String, message: String, style: NSAlert.Style, exitCode: Int32) -> Never {
    let app = NSApplication.shared
    app.setActivationPolicy(.regular)
    app.activate(ignoringOtherApps: true)

    let alert = NSAlert()
    alert.messageText = title
    alert.informativeText = message
    alert.alertStyle = style
    alert.addButton(withTitle: "Quit")
    alert.runModal()

    exit(exitCode)
}

@MainActor
final class MenuStatAppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private static let topAppCount = 5

    private let displayPreferences = DisplayPreferences.shared
    private let store = MenuStatStore(telemetry: TelemetryActor(), preferences: .shared)
    private let launchAtLogin = LaunchAtLoginController()
    private lazy var panelController = StatusPanelController(store: store, launchAtLogin: launchAtLogin)
    private var statusItem: NSStatusItem?
    private var statusMenu: NSMenu?
    /// Menu rows that change while the menu is open.
    private var readingItems: [(metric: MetricKind, item: NSMenuItem)] = []
    private var topAppItems: [NSMenuItem] = []
    private var displayedMetric: MetricKind?
    private var observationTasks: [Task<Void, Never>] = []

    /// A right click, or the Control+click that stands for it.
    static func isMenuClick(type: NSEvent.EventType, modifiers: NSEvent.ModifierFlags) -> Bool {
        type == .rightMouseUp || (type == .leftMouseUp && modifiers.contains(.control))
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.isVisible = true
        item.button?.font = MenuBarLabel.font
        item.button?.imagePosition = .imageLeading
        item.button?.imageHugsTitle = true
        item.button?.alignment = .center
        item.button?.isEnabled = true
        item.button?.target = self
        item.button?.action = #selector(statusItemClicked(_:))
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])

        let menu = NSMenu(title: "MenuStat")
        menu.autoenablesItems = false
        menu.delegate = self

        statusItem = item
        statusMenu = menu
        updateStatusItemTitle()
        updateStatusItemToolTip()

        observeSleepAndWake()
        observeStore()
        store.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        for task in observationTasks {
            task.cancel()
        }
        observationTasks = []
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        panelController.hide()
        store.stop()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        rebuildStatusMenu()
    }

    func menuWillOpen(_ menu: NSMenu) {
        store.setMenuOpen(true)
    }

    func menuDidClose(_ menu: NSMenu) {
        store.setMenuOpen(false)
    }

    @objc
    func statusItemClicked(_ sender: Any?) {
        if let event = NSApp.currentEvent, Self.isMenuClick(type: event.type, modifiers: event.modifierFlags) {
            showStatusMenu()
            return
        }
        panelController.toggle(relativeTo: statusItem?.button)
    }

    @objc
    func openDetails(_ sender: Any?) {
        panelController.show(relativeTo: statusItem?.button)
    }

    @objc
    func showAbout(_ sender: Any?) {
        NSApp.activate(ignoringOtherApps: true)

        let alert = NSAlert()
        alert.messageText = "MenuStat"
        let description = "Apple Silicon system monitor for CPU, memory, GPU, pressure, fans, and top-consuming apps."
        alert.informativeText = "\(versionDisplay)\n\(copyrightText)\n\n\(description)"
        alert.alertStyle = .informational
        alert.addButton(withTitle: "OK")
        alert.runModal()
        panelController.returnFocusIfUnloaded()
    }

    @objc
    func toggleLaunchAtLogin(_ sender: Any?) {
        launchAtLogin.setRegistered(!launchAtLogin.isRegistered)
        if let message = launchAtLogin.errorMessage {
            showLaunchAtLoginError(message)
        }
    }

    @objc
    func openLoginItems(_ sender: Any?) {
        launchAtLogin.openLoginItems()
    }

    @objc
    func setRefreshInterval(_ sender: NSMenuItem) {
        guard let rawValue = (sender.representedObject as? NSNumber)?.doubleValue,
              let interval = RefreshInterval(rawValue: rawValue)
        else { return }
        displayPreferences.refreshInterval = interval
    }

    @objc
    func setTopAppRows(_ sender: NSMenuItem) {
        guard let rawValue = (sender.representedObject as? NSNumber)?.intValue,
              let rows = TopAppRowCount(rawValue: rawValue)
        else { return }
        displayPreferences.topAppRows = rows
    }

    @objc
    func setPrimaryMetric(_ sender: NSMenuItem) {
        guard let rawValue = sender.representedObject as? String,
              let metric = MetricKind(rawValue: rawValue)
        else { return }
        displayPreferences.setPrimaryMetric(metric)
    }

    @objc
    func toggleVisibleSection(_ sender: NSMenuItem) {
        guard let rawValue = sender.representedObject as? String,
              let metric = MetricKind(rawValue: rawValue)
        else { return }
        displayPreferences.setVisible(!displayPreferences.isVisible(metric), for: metric)
    }

    @objc
    func quitMenuStat(_ sender: Any?) {
        NSApp.terminate(nil)
    }

    private func showStatusMenu() {
        guard let menu = statusMenu, let button = statusItem?.button else { return }
        // The menu must not open over the panel.
        panelController.hide()
        // The menu is built before `menuWillOpen`, so old readings must be gone now.
        store.expireStaleMetrics()
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.maxY + 2), in: button)
        panelController.returnFocusIfUnloaded()
    }

    private func updateStatusItemTitle() {
        guard let button = statusItem?.button else { return }
        let metric = displayPreferences.primaryMetric
        let title = store.menuBarTitle
        if displayedMetric != metric {
            displayedMetric = metric
            button.image = MenuBarLabel.symbolImage(for: metric)
        }
        if button.title != title {
            button.title = title
        }
    }

    private func updateStatusItemToolTip() {
        guard let button = statusItem?.button else { return }
        let toolTip = store.menuBarToolTip
        if button.toolTip != toolTip {
            button.toolTip = toolTip
            button.setAccessibilityLabel(toolTip)
        }
    }

    private func observeStore() {
        observationTasks = [
            Task { [weak self, store] in
                for await _ in Observations({ (store.preferences.primaryMetric, store.menuBarTitle) }) {
                    self?.updateStatusItemTitle()
                }
            },
            Task { [weak self, store] in
                for await _ in Observations({ store.menuBarToolTip }) {
                    self?.updateStatusItemToolTip()
                }
            },
            Task { [weak self, store] in
                // A closed menu is rebuilt by `menuNeedsUpdate`.
                for await _ in Observations({ store.snapshot.updatedAt }) where store.isMenuOpen {
                    self?.updateMenuReadings()
                }
            }
        ]
    }

    private func observeSleepAndWake() {
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(systemWillSleep(_:)), name: NSWorkspace.willSleepNotification, object: nil)
        center.addObserver(self, selector: #selector(systemDidWake(_:)), name: NSWorkspace.didWakeNotification, object: nil)
        center.addObserver(self, selector: #selector(screensDidSleep(_:)), name: NSWorkspace.screensDidSleepNotification, object: nil)
        center.addObserver(self, selector: #selector(screensDidWake(_:)), name: NSWorkspace.screensDidWakeNotification, object: nil)
    }

    @objc
    private func systemWillSleep(_ notification: Notification) {
        store.pause(.system)
    }

    @objc
    private func systemDidWake(_ notification: Notification) {
        store.resume(.system)
    }

    @objc
    private func screensDidSleep(_ notification: Notification) {
        store.pause(.display)
    }

    @objc
    private func screensDidWake(_ notification: Notification) {
        store.resume(.display)
    }

    private var copyrightText: String {
        "Copyright © \(Self.currentYear) Adhish Thite"
    }

    private var versionDisplay: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String

        switch (version?.isEmpty == false ? version : nil, build?.isEmpty == false ? build : nil) {
        case let (version?, build?):
            return "Version \(version) (\(build))"
        case let (version?, nil):
            return "Version \(version)"
        case let (nil, build?):
            return "Build \(build)"
        case (nil, nil):
            return "Version unavailable"
        }
    }

    private static var currentYear: Int {
        Calendar.current.component(.year, from: Date())
    }

    private func showLaunchAtLoginError(_ message: String) {
        NSApp.activate(ignoringOtherApps: true)

        let alert = NSAlert()
        alert.messageText = "Could Not Update Launch at Login"
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.addButton(withTitle: "OK")
        if launchAtLogin.needsApproval {
            alert.addButton(withTitle: "Open Login Items")
        }
        if alert.runModal() == .alertSecondButtonReturn {
            launchAtLogin.openLoginItems()
        } else {
            panelController.returnFocusIfUnloaded()
        }
    }
}

private extension MenuStatAppDelegate {
    func rebuildStatusMenu() {
        guard let menu = statusMenu else { return }
        menu.removeAllItems()
        addHeaderItems(to: menu)
        addPreferenceItems(to: menu)
        addUtilityItems(to: menu)
        addTopCPUItems(to: menu)
        addQuitItem(to: menu)
        updateMenuReadings()
    }

    func addHeaderItems(to menu: NSMenu) {
        addDisabledItem(title: "MenuStat", to: menu)
        addDisabledItem(title: versionDisplay, to: menu)
        menu.addItem(.separator())
        readingItems = MetricKind.allCases.map { ($0, addDisabledItem(title: "", to: menu)) }
        menu.addItem(.separator())

        let openItem = NSMenuItem(title: "Open Details", action: #selector(openDetails(_:)), keyEquivalent: "")
        openItem.target = self
        openItem.isEnabled = true
        menu.addItem(openItem)
    }

    func addPreferenceItems(to menu: NSMenu) {
        menu.addItem(submenuItem(title: "Refresh Interval", submenu: refreshRateMenu()))
        menu.addItem(submenuItem(title: "Top App Rows", submenu: topAppRowsMenu()))
        menu.addItem(submenuItem(title: "Menu Bar Metric", submenu: menuBarMetricMenu()))
        menu.addItem(submenuItem(title: "Visible Sections", submenu: visibleSectionsMenu()))
    }

    func addUtilityItems(to menu: NSMenu) {
        launchAtLogin.refresh()
        let launchAtLoginItem = NSMenuItem(
            title: launchAtLogin.needsApproval ? "Launch at Login (Needs Approval)" : "Launch at Login",
            action: #selector(toggleLaunchAtLogin(_:)),
            keyEquivalent: ""
        )
        launchAtLoginItem.target = self
        launchAtLoginItem.state = launchAtLogin.needsApproval ? .mixed : (launchAtLogin.isRegistered ? .on : .off)
        launchAtLoginItem.isEnabled = true
        menu.addItem(launchAtLoginItem)

        if launchAtLogin.needsApproval {
            let approveItem = NSMenuItem(title: "Open Login Items", action: #selector(openLoginItems(_:)), keyEquivalent: "")
            approveItem.target = self
            approveItem.isEnabled = true
            menu.addItem(approveItem)
        }

        let aboutItem = NSMenuItem(title: "About MenuStat", action: #selector(showAbout(_:)), keyEquivalent: "")
        aboutItem.target = self
        aboutItem.isEnabled = true
        menu.addItem(aboutItem)

        addDisabledItem(title: copyrightText, to: menu)
        menu.addItem(.separator())
    }

    func addTopCPUItems(to menu: NSMenu) {
        addDisabledItem(title: "Top CPU Apps", to: menu)
        topAppItems = (0..<Self.topAppCount).map { _ in addDisabledItem(title: "", to: menu) }
        menu.addItem(.separator())
    }

    /// Changes titles in place, so an open menu does not jump.
    func updateMenuReadings() {
        let snapshot = store.snapshot
        for (metric, item) in readingItems {
            item.title = metric.menuRow(snapshot)
            if metric == .pressure {
                item.image = snapshot.pressure.value.flatMap { dot($0.tint) }
            }
        }

        let titles = snapshot.apps.menuRows(limit: Self.topAppCount)
        for (index, item) in topAppItems.enumerated() {
            item.isHidden = index >= titles.count
            if index < titles.count { item.title = titles[index] }
        }
    }

    func dot(_ color: ThemeColor) -> NSImage? {
        let configuration = NSImage.SymbolConfiguration(pointSize: 8, weight: .regular)
            .applying(NSImage.SymbolConfiguration(paletteColors: [color.nsColor]))
        return NSImage(systemSymbolName: "circle.fill", accessibilityDescription: nil)?.withSymbolConfiguration(configuration)
    }

    func addQuitItem(to menu: NSMenu) {
        let quitItem = NSMenuItem(title: "Quit MenuStat", action: #selector(quitMenuStat(_:)), keyEquivalent: "q")
        quitItem.target = self
        quitItem.isEnabled = true
        menu.addItem(quitItem)
    }

    func refreshRateMenu() -> NSMenu {
        let menu = NSMenu()
        for interval in RefreshInterval.allCases {
            let item = NSMenuItem(title: interval.title, action: #selector(setRefreshInterval(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = interval.rawValue
            item.state = displayPreferences.refreshInterval == interval ? .on : .off
            menu.addItem(item)
        }
        return menu
    }

    func topAppRowsMenu() -> NSMenu {
        let menu = NSMenu()
        for rows in TopAppRowCount.allCases {
            let item = NSMenuItem(title: rows.title, action: #selector(setTopAppRows(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = rows.rawValue
            item.state = displayPreferences.topAppRows == rows ? .on : .off
            menu.addItem(item)
        }
        return menu
    }

    func menuBarMetricMenu() -> NSMenu {
        let menu = NSMenu()
        for metric in MetricKind.allCases {
            let item = NSMenuItem(title: metric.title, action: #selector(setPrimaryMetric(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = metric.rawValue
            item.state = displayPreferences.primaryMetric == metric ? .on : .off
            menu.addItem(item)
        }
        return menu
    }

    func visibleSectionsMenu() -> NSMenu {
        let menu = NSMenu()
        for section in MetricKind.allCases {
            let item = NSMenuItem(title: section.title, action: #selector(toggleVisibleSection(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = section.rawValue
            item.state = displayPreferences.isVisible(section) ? .on : .off
            item.isEnabled = displayPreferences.isVisible(section) ? displayPreferences.visibleSections.count > 1 : true
            menu.addItem(item)
        }
        return menu
    }

    func submenuItem(title: String, submenu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = submenu
        return item
    }

    @discardableResult
    func addDisabledItem(title: String, to menu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        menu.addItem(item)
        return item
    }
}
