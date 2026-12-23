import Observation
import ServiceManagement

/// The part of `SMAppService` that the app uses, so tests never change the real login items.
@MainActor
protocol LoginItemService {
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() throws
}

extension SMAppService: LoginItemService {}

/// One state for the settings popover and the status menu.
@MainActor
@Observable
final class LaunchAtLoginController {
    private(set) var status: SMAppService.Status
    /// The failure of the last change, until the next one.
    private(set) var errorMessage: String?

    @ObservationIgnored private let service: any LoginItemService
    @ObservationIgnored private let openSettings: () -> Void

    init(
        service: any LoginItemService = SMAppService.mainApp,
        openSettings: @escaping () -> Void = { SMAppService.openSystemSettingsLoginItems() }
    ) {
        self.service = service
        self.openSettings = openSettings
        status = service.status
    }

    /// Also true while macOS waits for approval, so that turning it off removes the pending item.
    var isRegistered: Bool {
        status == .enabled || status == .requiresApproval
    }

    var needsApproval: Bool {
        status == .requiresApproval
    }

    /// The user can change the status in System Settings.
    func refresh() {
        status = service.status
    }

    func setRegistered(_ registered: Bool) {
        errorMessage = nil
        do {
            if registered {
                try service.register()
            } else {
                try service.unregister()
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        refresh()
    }

    func openLoginItems() {
        openSettings()
    }
}
